"""Run real transition and zoom wiring against controllable WebKit callbacks.

The app controllers are not part of the helper Swift package. Extract their
methods and callbacks (apart from access control and IBAction) so regressions exercise
production logic, rather than a second implementation of the state machine.
This does not replace native visual verification.
"""
from pathlib import Path
import subprocess
import tempfile

source = (Path(__file__).resolve().parents[1] / 'md-preview/Document/MainSplitViewController.swift').read_text()
content_source = (Path(__file__).resolve().parents[1] / 'md-preview/Document/ContentViewController.swift').read_text()

def method(name, source=source):
    start = source.index('    ' + name)
    opening = source.index('{', start)
    depth = 1
    end = opening + 1
    while depth:
        depth += (source[end] == '{') - (source[end] == '}')
        end += 1
    return source[start:end].replace('private func', 'func').replace('@IBAction ', '')

swift = '''
import Foundation
struct SourceScrollAnchor {}
struct Deadline { static func now() -> Self { Self() }; static func +(lhs: Self, rhs: Double) -> Self { lhs } }
@MainActor enum DispatchQueue {
    static let main = Queue()
    final class Queue {
        var pending: [() -> Void] = []
        var deadlines: [() -> Void] = []
        func async(_ body: @escaping () -> Void) { pending.append(body) }
        func asyncAfter(deadline: Deadline, execute: @escaping () -> Void) { deadlines.append(execute) }
    }
}
@MainActor final class View {
    var alphaValue: Double = 1; var isHidden = false
    var translatesAutoresizingMaskIntoConstraints = true
}
@MainActor final class Host { func installEditorOverlay(_ editor: EditorViewController) {} }
@MainActor final class EditorViewController {
    let view = View()
    var editorDidBecomeReady: (() -> Void)?
    var anchorCallback: ((SourceScrollAnchor?) -> Void)?
    var scrollCallback: (() -> Void)?
    var findOverlay: View?
    func loadViewIfNeeded() {}
    func load(markdown: String, assetBaseURL: URL?) {}
    private(set) var pageZoom: Double = 1
    func applyPageZoom(_ zoom: Double) { pageZoom = zoom }
    func fetchScrollAnchor(_ body: @escaping (SourceScrollAnchor?) -> Void) { anchorCallback = body }
    func applyScrollProgress(_ p: Double, sourceAnchor: SourceScrollAnchor?, completion: @escaping () -> Void) { scrollCallback = completion }
    func focusEditor() {}
}
// Stand in only for WebKit's zoom backend. Controller actions and both
// callback assignments below are extracted from production, unchanged.
@MainActor final class ZoomWebView {
    var zoomDidChange: ((Double) -> Void)?
    var pageZoom: Double = 1 {
        didSet { zoomDidChange?(pageZoom) }
    }
    var persistedZoom: Double = 1
    func zoomIn() { pageZoom += 0.25 }
    func zoomOut() { pageZoom -= 0.25 }
    func resetZoom() { pageZoom = 1 }
    func applyPersistedZoom() { pageZoom = persistedZoom }
    func applyPageZoom(_ zoom: Double) { pageZoom = zoom }
    func afterNextPagePaint(_ body: @escaping () -> Void) { body() }
}
enum MarkdownHTML { static let preferredPageWidth: Double = 820 }
// Stand in for the zoom scale and the saved zoom, which a window with no
// web view uses directly.
@MainActor enum TextSizeSetting { static var currentZoom: Double = 1 }
@MainActor enum MarkdownWebView {
    static var storedZooms: [CGFloat] = []
    static func nextZoomStep(from current: CGFloat, increasing: Bool) -> CGFloat { current + (increasing ? 0.25 : -0.25) }
    static func clampedZoom(_ value: CGFloat) -> CGFloat { value }
    static func storeZoom(_ zoom: CGFloat, forKey key: String) { storedZooms.append(zoom) }
}
final class Constraint { var constant: Double = 0 }
final class NativeRenderer { var textZoom: Double = 1; var isEditable = false }
typealias NativeRendererView = NativeRenderer
@MainActor final class Preview {
    let view = View()
    var nativeRenderer: NativeRenderer?
    var pendingAnchorRestored: (() -> Void)?
    var restoreCompletion: (() -> Void)?
    let webView = ZoomWebView()
    lazy var installedWebView: ZoomWebView? = webView
    static let pageZoomDefaultsKey = "zoom"
    var webViewCenteredLeadingConstraint: Constraint? = Constraint()
    var zoomDidChange: ((Double) -> Void)?
    var scrollProgress: Double = 0
    func sourceScrollAnchor(_ completion: (SourceScrollAnchor?) -> Void) { completion(nil) }
    func prepareToRestoreSourceScrollAnchor(_ anchor: SourceScrollAnchor?) {}
    func restoreSourceScrollAnchor(_ anchor: SourceScrollAnchor, completion: (() -> Void)? = nil) { restoreCompletion = completion }
'''
swift += '\n'.join(method(name, content_source) for name in [
    'func zoomIn()', 'func zoomOut()', 'func resetZoom()', 'var pageZoom:',
    'func applyTextSizeSetting()', 'private func stepZoom(',
    'private func setZoomWithoutWebView(', 'private func zoomChanged(',
    'private func pinchZoom(',
])
swift += '\n    init() {\n' + method('    webView.zoomDidChange =', content_source) + '\n    }\n}\n'
swift += '''
@MainActor final class Controller {
    var cachedEditorViewController: EditorViewController? = EditorViewController()
    var contentViewController: Preview? = Preview()
    var isEditorPreparing = false
    var isEditorVisible = false
    var isEditorExiting = false
    var pendingExitCompletions: [() -> Void] = []
    var layeredContentViewController: Host? = Host()
    var findOverlayView: View?
    var editModeGeneration = UUID()
    var pendingSourceScrollAnchor: SourceScrollAnchor?
    var isSourceScrollAnchorResolved = true
    var isEditorDOMReady = true
    var pendingPreviewScrollProgress: Double = 0
    var shouldAutofocusEditor = false
    func refreshFindAfterModeChange() {}
'''
swift += '\n'.join(method(name) for name in [
    '@IBAction func zoomInDocument', '@IBAction func zoomOutDocument',
    '@IBAction func resetDocumentZoom', 'func applyTextSizeSetting()',
    'var isNativeEditing:', 'var isEditingDocument:', 'var editorViewController:',
    'func enterNativeEditMode', 'func enterEditMode',
    'private func revealEditorIfPrepared', 'func exitEditMode'
])
swift += '\n    init() {\n' + method('    contentViewController?.zoomDidChange =') + '\n    }\n}\n'
swift += '''
@MainActor func probe() {
    let zoomController = Controller()
    let preview = zoomController.contentViewController!
    preview.webView.pageZoom = 1.5
    let editor = zoomController.enterEditMode(markdown: "Keep this editor open")
    precondition(editor.pageZoom == 1.5, "Editor must inherit zoom on entry")
    editor.editorDidBecomeReady?()
    editor.scrollCallback?()
    DispatchQueue.main.pending.forEach { $0() }
    DispatchQueue.main.pending.removeAll()
    DispatchQueue.main.deadlines.removeAll()
    precondition(zoomController.isEditorVisible, "Zoom regression requires an open editor")
    zoomController.zoomInDocument(nil)
    precondition(editor.pageZoom == 1.75, "Zoom In must update the open editor")
    zoomController.zoomOutDocument(nil)
    precondition(editor.pageZoom == 1.5, "Zoom Out must update the open editor")
    zoomController.resetDocumentZoom(nil)
    precondition(editor.pageZoom == 1, "Reset must update the open editor")
    preview.webView.persistedZoom = 0.9
    zoomController.applyTextSizeSetting()
    precondition(editor.pageZoom == 0.9, "Settings must update the open editor")
    precondition(zoomController.editorViewController === editor,
                 "Zoom must preserve the existing editor")
    print("PASS: live editor zoom in, zoom out, reset, and Settings synchronization")

    // A window that shows its document in the native renderer has no web
    // view: the native page has the text size.
    let native = Preview()
    native.installedWebView = nil
    let page = NativeRenderer()
    native.nativeRenderer = page
    var reported: [Double] = []
    native.zoomDidChange = { reported.append($0) }
    native.zoomIn()
    precondition(page.textZoom == 1.25 && native.pageZoom == 1.25, "Zoom In must reach the native page")
    native.zoomIn()
    native.zoomOut()
    precondition(page.textZoom == 1.25, "Zoom Out must reach the native page")
    native.resetZoom()
    precondition(page.textZoom == 1, "Reset must reach the native page")
    precondition(MarkdownWebView.storedZooms == [1.25, 1.5, 1.25, 1], "Each zoom step must be saved")
    native.resetZoom()
    precondition(reported == [1.25, 1.5, 1.25, 1], "Each change is reported one time, and no change is not")
    TextSizeSetting.currentZoom = 0.9
    native.applyTextSizeSetting()
    precondition(page.textZoom == 0.9, "Settings must update the native page")
    precondition(MarkdownWebView.storedZooms.count == 4, "A size from Settings is saved by Settings")
    precondition(native.webView.pageZoom == 1, "No web view was used")
    print("PASS: zoom in, zoom out, reset, and Settings in a window with no web view")

    // A pinch on the native page: each step reaches the page and the
    // toolbar, and only the end of the gesture is saved.
    MarkdownWebView.storedZooms.removeAll()
    reported.removeAll()
    native.pinchZoom(to: 1.1, ended: false)
    native.pinchZoom(to: 1.3, ended: false)
    precondition(page.textZoom == 1.3 && reported == [1.1, 1.3], "A pinch must reach the native page and the toolbar")
    precondition(MarkdownWebView.storedZooms.isEmpty, "A pinch must not be saved during the gesture")
    native.pinchZoom(to: 1.3, ended: true)
    precondition(MarkdownWebView.storedZooms == [1.3], "The end of a pinch must save its zoom")
    // A native window that has a web view behind the page: the web view
    // has the zoom, and the page follows it.
    let behind = Preview()
    let behindPage = NativeRenderer()
    behind.nativeRenderer = behindPage
    MarkdownWebView.storedZooms.removeAll()
    behind.pinchZoom(to: 1.4, ended: false)
    precondition(behind.webView.pageZoom == 1.4 && behindPage.textZoom == 1.4, "A pinch must go through the web view when there is one")
    behind.pinchZoom(to: 1.4, ended: true)
    precondition(MarkdownWebView.storedZooms == [1.4], "The end of a pinch must save the zoom of the web view")
    print("PASS: a pinch on the native page, with and without a web view")

    let a = Controller()
    a.isEditorPreparing = true
    a.cachedEditorViewController!.view.alphaValue = 0
    a.revealEditorIfPrepared(a.cachedEditorViewController!)
    let queuedEntry = a.cachedEditorViewController!.scrollCallback!
    var exitCount = 0
    a.exitEditMode(waitForPreviewRender: false, completion: { exitCount += 1 })
    queuedEntry()
    DispatchQueue.main.pending.forEach { $0() }
    precondition(!a.isEditorVisible, "Exit during preparation must cancel reveal")
    let exitGeneration = a.editModeGeneration
    _ = a.enterEditMode(markdown: "new entry")
    precondition(a.editModeGeneration == exitGeneration, "Entry invalidated a pending exit")
    precondition(a.isEditingDocument, "Pending exit lost its editing state")
    a.cachedEditorViewController!.anchorCallback?(SourceScrollAnchor())
    precondition(exitCount == 0, "Exit completed before restoration")
    a.contentViewController!.restoreCompletion?()
    precondition(exitCount == 1, "Exit completion was lost")
    precondition(!a.isEditingDocument, "Completed exit still reports editing")

    let b = Controller()
    b.isEditorVisible = true
    b.contentViewController!.view.isHidden = true
    var renderStarts = 0
    var navigationStarts = 0
    b.exitEditMode(waitForPreviewRender: true,
                   renderPreview: { renderStarts += 1 },
                   completion: {
        precondition(!b.isEditingDocument, "Navigation must wait until editing has ended")
        navigationStarts += 1
        _ = b.enterEditMode(markdown: "next file")
    })
    b.cachedEditorViewController!.anchorCallback?(SourceScrollAnchor())
    precondition(renderStarts == 1, "Render-wait exit must start rendering before reveal")
    precondition(navigationStarts == 0, "Navigation began while the outgoing editor was exiting")
    precondition(b.contentViewController!.view.isHidden, "Render-wait exit revealed too early")
    let oldDeadline = DispatchQueue.main.deadlines.last!
    b.contentViewController!.pendingAnchorRestored?()
    precondition(navigationStarts == 1, "Navigation did not complete after the swap")
    precondition(b.isEditorPreparing, "Next file could not enter edit mode")
    oldDeadline()
    precondition(navigationStarts == 1, "Fallback repeated navigation")
    // A new entry completes before a second anchored exit begins.
    b.isEditorPreparing = false
    b.isEditorVisible = true
    b.contentViewController!.view.isHidden = true
    b.contentViewController!.pendingAnchorRestored = nil
    b.exitEditMode(waitForPreviewRender: true, completion: {})
    b.cachedEditorViewController!.anchorCallback?(SourceScrollAnchor())
    oldDeadline()
    precondition(b.contentViewController!.pendingAnchorRestored != nil, "Old deadline stole current callback")
    precondition(b.contentViewController!.view.isHidden, "Old deadline revealed preview")
    b.contentViewController!.pendingAnchorRestored?()
    precondition(!b.contentViewController!.view.isHidden, "Current restoration must reveal preview")

    let c = Controller()
    c.isEditorVisible = true
    c.contentViewController!.view.isHidden = true
    var completed = 0
    c.exitEditMode(waitForPreviewRender: false, completion: { completed += 1 })
    var duplicateCompleted = 0
    c.exitEditMode(waitForPreviewRender: false, completion: { duplicateCompleted += 1 })
    c.cachedEditorViewController!.anchorCallback?(SourceScrollAnchor())
    precondition(c.contentViewController!.view.isHidden, "Preview revealed before restoration")
    precondition(completed == 0 && duplicateCompleted == 0, "No-render exit completed too early")
    c.contentViewController!.restoreCompletion?()
    precondition(!c.contentViewController!.view.isHidden, "Completed restoration must reveal preview")
    precondition(c.cachedEditorViewController!.view.isHidden, "Completed exit must hide editor")
    c.contentViewController!.restoreCompletion?()
    precondition(completed == 1 && duplicateCompleted == 1, "Exit callbacks must settle exactly once")
    let d = Controller()
    d.isEditorVisible = true
    var immediate = 0
    d.exitEditMode(waitForPreviewRender: false, completion: { immediate += 1 })
    d.cachedEditorViewController!.anchorCallback?(nil)
    precondition(immediate == 1 && !d.isEditingDocument, "No-anchor exit must settle immediately")
    let e = Controller()
    e.isEditorVisible = true
    var events: [String] = []
    e.exitEditMode(waitForPreviewRender: true,
                   renderPreview: { events.append("render") },
                   completion: { events.append("complete") })
    e.cachedEditorViewController!.anchorCallback?(nil)
    precondition(events == ["render", "complete"], "Unanchored render must precede navigation")

    let f = Controller()
    f.isEditorVisible = true
    var fallbackCompletions = 0
    f.exitEditMode(waitForPreviewRender: true, completion: { fallbackCompletions += 1 })
    f.cachedEditorViewController!.anchorCallback?(SourceScrollAnchor())
    let fallback = DispatchQueue.main.deadlines.last!
    fallback()
    fallback()
    precondition(fallbackCompletions == 1 && !f.isEditingDocument,
                 "Missing render callback must still finish navigation exactly once")
    // Edit Mode in the native renderer's view: the view takes the keys,
    // no web editor comes in, and the exit ends at once.
    let n = Controller()
    precondition(n.enterNativeEditMode() == nil, "No native view, no native Edit Mode")
    n.contentViewController!.nativeRenderer = NativeRenderer()
    precondition(n.enterNativeEditMode() != nil)
    precondition(n.isNativeEditing && n.isEditingDocument, "The native view must count as editing")
    precondition(n.editorViewController == nil, "The web editor is not the editor in the native view")
    precondition(!n.isEditorPreparing && !n.isEditorVisible, "No web editor may be prepared")
    var nativeRendered = 0, nativeDone = 0
    n.exitEditMode(waitForPreviewRender: true,
                   renderPreview: { nativeRendered += 1 },
                   completion: { nativeDone += 1 })
    precondition(nativeRendered == 1 && nativeDone == 1, "The native exit has nothing to wait for")
    precondition(!n.isEditingDocument && !n.contentViewController!.nativeRenderer!.isEditable)

    print("PASS: preparation cancellation, stale deadline rejection, restoration ordering, file navigation, and Edit Mode in the native view")
}
await probe()
'''
with tempfile.TemporaryDirectory(prefix='mode-review-probe-') as directory:
    path = Path(directory) / 'probe.swift'
    path.write_text(swift)
    subprocess.run(['swift', str(path)], check=True)
