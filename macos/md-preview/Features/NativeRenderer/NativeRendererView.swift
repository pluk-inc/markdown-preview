//
//  NativeRendererView.swift
//  md-preview
//
//  The native renderer's view (`RendererSetting.native`). The
//  Markdown core in `markdown-core/` (Odin) does the work: md4c parses,
//  CoreText shapes the text and breaks the lines, and Metal draws one quad
//  per glyph into a layer of this view. This view owns the layer, the
//  scroll position, and the input.
//
//  Scrolling is AppKit's: an `NSScrollView` that paints the page color,
//  with an empty document view as tall as the page. It gives the scroll
//  bar, momentum, and the elastic ends; this view reads its offset and
//  draws the page there. The Metal layer is in the document view, over
//  the part that shows, so the system's edge under the toolbar covers it.
//
//  Drawing follows the display, not the events: a scroll or a selection
//  change only asks the render loop for a frame, and the loop draws one
//  frame for each refresh of the display, off the main thread
//  (`NativeRenderLoop`). A draw can wait for a drawable and can make glyph
//  bitmaps, and on the main thread that made the scroll fall behind the
//  fingers.
//
//  The core is a static archive that the "Build Markdown Core" phase makes
//  and the app target links. `MDCore` is its C header, as a module.
//

import AppKit
import AVFAudio
import SwiftUI
import Translation
import MDCore
import QuartzCore
import QuickLookUI

final class NativeRendererView: NSView {
    /// The core's renderer. Read in `deinit`, which is why it is unsafe.
    nonisolated(unsafe) private(set) var ctx: UnsafeMutableRawPointer?
    private var hasDocument = false
    private let scrollView = NSScrollView()
    private let page = PageArea()
    /// The core's number of its layout at the last look
    /// (`mdcore_page_area`). What the view has from another one (the
    /// places of the check boxes) is old.
    private var layoutRevision = 0
    /// Draws the frames off the main thread, so work that makes glyphs or
    /// breaks lines does not hold it.
    /// Read in `deinit`, which is why it is unsafe.
    nonisolated(unsafe) private var renderLoop: NativeRenderLoop!
    /// True while the scroll view takes the offset of a scroll that the
    /// render loop animates: that frame is drawn already.
    private var followsRenderLoop = false
    private var laidOutSize = NSSize.zero
    private var laidOutPageWidth: CGFloat = 0
    private var laidOutScale = 0.0

    /// The Metal layer that the core draws the page into.
    private let canvas = PageCanvas()

    nonisolated override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        // This view's own layer is plain and shows nothing (the Metal
        // layer is the canvas's): AppKit never draws it (`updateLayer`).
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        ctx = mdcore_create(Unmanaged.passUnretained(canvas.layer!).toOpaque())
        renderLoop = NativeRenderLoop(ctx: ctx)
        figureDrawer = NativeFigureDrawer(ctx: ctx)
        Self.giveFigureMessages(to: ctx)
        Self.giveAlertTitles(to: ctx)
        renderLoop.didDraw = { [weak self] step in
            self?.frameDidDraw(step)
        }
        renderLoop.didWantImages = { [weak self] in
            self?.loadWantedImages()
        }
        NativeSVGDrawing.register()
        imageAnimator.ctx = ctx
        imageAnimator.reset(store: imageStore)
        imageAnimator.canMove = { [weak self] in self?.imagesMove ?? false }
        imageAnimator.didShow = { [weak self] in self?.setNeedsDraw() }
        // The core needs a style before its first document.
        giveStyleToCore()

        page.owner = self
        scrollView.frame = bounds
        scrollView.autoresizingMask = [.width, .height]
        // The page color (`applyStyle`).
        scrollView.drawsBackground = true
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        // The owner says how much of the view is covered at its top (`topInset`).
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.documentView = page
        // First, so it is under the caret, the check boxes, and the rings.
        page.addSubview(canvas)
        addSubview(scrollView)
        // A view that is made at its last size gets no new size and can
        // open a document that does not scroll.
        placeCanvas()
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(pageDidScroll),
            name: NSView.boundsDidChangeNotification, object: scrollView.contentView
        )
        // A scroll bar that takes room (the system setting "always", or a
        // mouse) has its strip at the right edge; see `pageWidth`.
        NotificationCenter.default.addObserver(
            self, selector: #selector(scrollerStyleDidChange),
            name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil
        )
        // A scroll by hand takes over from a scroll that the keyboard started.
        NotificationCenter.default.addObserver(
            self, selector: #selector(userWillScroll),
            name: NSScrollView.willStartLiveScrollNotification, object: scrollView
        )
        // The reader can ask the system for less motion: pictures that
        // move stop then.
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(imagesCanMoveChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
        )
    }

    /// Room below the end of the page, for a control that the host puts
    /// over the lower edge of the view (the Copy button of a Quick Look
    /// preview): the last line scrolls up from under it.
    var bottomInset: CGFloat = 0 {
        didSet {
            guard bottomInset != oldValue else { return }
            scrollView.contentInsets = NSEdgeInsets(top: topInset, left: 0, bottom: bottomInset, right: 0)
        }
    }

    /// The offset of the page in the view, in points. Below `topScrollY`
    /// and past the end while the scroll view stretches at an end.
    private var scrollY: CGFloat { scrollView.contentView.bounds.origin.y }

    /// The height of the strip at the top of the view that is covered: by
    /// the toolbar, and by a bar that the app puts below it (the find bar).
    /// The page starts below the strip and scrolls under it. For a view
    /// that starts below the toolbar (macOS 15), only the bars of the app.
    var topInset: CGFloat = 0 {
        didSet {
            guard topInset != oldValue else { return }
            // A page at its top stays at its top.
            let wasAtTop = scrollY <= topScrollY + 0.5
            endScrollAnimation()
            scrollView.contentInsets = NSEdgeInsets(top: topInset, left: 0, bottom: bottomInset, right: 0)
            // The first line that the reader sees is another one now.
            mdcore_set_top_inset(ctx, topInset)
            updateCoveredEdgeBacking()
            updateTopEdgePocket()
            if wasAtTop { scroll(toY: topScrollY) }
            setNeedsDraw()
        }
    }

    /// A hard edge with its line under the covered strip: for a bar of the
    /// app below the toolbar (the find bar), as the web view has it there.
    /// The system's own edge of a scroll view is soft below the title bar,
    /// so the page shows sharp behind such a bar, and no public call asks
    /// for more. The edge is a view of the scroll view, `NSScrollPocket`,
    /// which is private: it is found by name, and its style is set only
    /// when it has the setter. With none of it (another system) the strip
    /// is as it is without. A second view of that class over the scroll
    /// view is not the way: its blur of the page is darker than the edge
    /// under the title bar, so the rows of the header do not match.
    var showsTopEdgeLine = false {
        didSet {
            guard showsTopEdgeLine != oldValue else { return }
            updateTopEdgePocket()
        }
    }

    private func updateTopEdgePocket() {
        guard let pocketClass = NSClassFromString("NSScrollPocket") else { return }
        // The values of its two enumerations that are used here.
        let topEdge = 0, softStyle = 0, hardStyle = 2
        let style = showsTopEdgeLine && topInset > 0 ? hardStyle : softStyle
        for pocket in scrollView.subviews where pocket.isKind(of: pocketClass) {
            // A key that the view does not have raises an exception.
            guard pocket.responds(to: NSSelectorFromString("edge")),
                  pocket.responds(to: NSSelectorFromString("setStyle:")),
                  pocket.value(forKey: "edge") as? Int == topEdge else { continue }
            pocket.setValue(style, forKey: "style")
        }
    }

    /// The system backs the covered top edge of a scroll view itself: the
    /// page shows through, blurred, with a line that closes the strip. It
    /// sizes that backing from the scroll view's safe area, which has only
    /// the window's own chrome in it. This adds the rest of `topInset` (a
    /// bar of the app below the toolbar), so the backing covers all of the
    /// strip, as WebKit's does in the web view. The place of the page does
    /// not depend on it: that is `contentInsets`, set by hand.
    private func updateCoveredEdgeBacking() {
        let extra = max(0, topInset - safeAreaInsets.top)
        if scrollView.additionalSafeAreaInsets.top != extra {
            scrollView.additionalSafeAreaInsets = NSEdgeInsets(top: extra, left: 0, bottom: 0, right: 0)
        }
    }

    override func layout() {
        // The safe area of this view can have changed (the tab bar came
        // or went) with no new `topInset`.
        updateCoveredEdgeBacking()
        // The frame of a new style (`applyStyle`), when no new size in this
        // turn drew it already. Before the scroll view's layout, which then
        // has the page's new height.
        relayout()
        super.layout()
        // The address of a link stays in the corner of a view that has
        // another size now.
        linkAddress?.place(in: bounds)
        updateTopEdgePocket()
    }

    /// The offset at the top of the page. The page does not start at 0:
    /// the core moves its top when a part above the reader gets its real
    /// height, so the text that shows keeps its offset (`updatePageArea`).
    private var topScrollY: CGFloat { page.frame.minY - scrollView.contentInsets.top }

    /// The height of the part of the view that the toolbar does not cover.
    private var visibleHeight: CGFloat { scrollView.contentView.bounds.height - scrollView.contentInsets.top }

    /// An offset, kept inside the page.
    private func clamped(_ y: CGFloat) -> CGFloat {
        Self.clamped(
            y, top: page.frame.minY, height: page.frame.height,
            inset: scrollView.contentInsets.top, viewHeight: scrollView.contentView.bounds.height,
            bottom: scrollView.contentInsets.bottom
        )
    }

    /// An offset, kept inside a page that is `height` tall from `top`
    /// down, in a view whose first `inset` points are covered, with
    /// `bottom` points of room below the end of the page.
    nonisolated private static func clamped(
        _ y: CGFloat, top: CGFloat, height: CGFloat, inset: CGFloat, viewHeight: CGFloat, bottom: CGFloat
    ) -> CGFloat {
        min(max(top - inset, y), max(top - inset, top + height + bottom - viewHeight))
    }

    @objc private func scrollerStyleDidChange() {
        relayout()
    }

    /// The width that the page is laid out in. A scroll bar that takes
    /// room has its strip free at all times, also while a short document
    /// shows no bar: the width of the page then does not depend on its
    /// height, so a bar that comes or goes starts no second layout.
    var pageWidth: CGFloat {
        guard scrollView.scrollerStyle == .legacy else { return bounds.width }
        return max(bounds.width - NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy), 1)
    }

    /// Keeps the canvas over the part of the page that shows, as large as
    /// this view, so it stays in place on the screen while the page under
    /// it scrolls. The page's coordinates are the clip view's (its bounds
    /// start at its frame), so that part starts at the offset. In the same
    /// transaction as the scroll, so the canvas does not move for a frame.
    private func placeCanvas() {
        let frame = NSRect(x: 0, y: scrollY, width: bounds.width, height: bounds.height)
        if canvas.frame != frame { canvas.frame = frame }
    }

    @objc private func pageDidScroll() {
        placeCanvas()
        // The core takes the reader's place from the last offset that it
        // heard of, when the layout changes.
        mdcore_note_scroll(ctx, scrollY)
        // The window of an input method goes with the caret.
        if markedText != nil { inputContext?.invalidateCharacterCoordinates() }
        // The pills go with their block (a conversion, no call of the
        // core), and then another place of the page is under the pointer.
        followPills()
        // The controls on the edges of a table are at the place of
        // before: they go, and the look at the pointer that follows shows
        // them again. The pill of the table goes with its table.
        tableHandles?.scrolled()
        noteScrolling()
        updatePointerShape()
        updateTaskCheckBoxes()
        updateCodeScrollers()
        scrollDidChange?()
        guard !followsRenderLoop else { return }
        setNeedsDraw()
    }

    // MARK: Frames

    /// The keyboard scroll in progress: its number in the render loop and
    /// the offset that it goes to.
    private var scrollAnimation: (scroll: Int, target: CGFloat)?

    /// False without a document or a size: there is nothing to draw then.
    private var hasPageToDraw: Bool { hasDocument && bounds.width > 0 && bounds.height > 0 }

    /// Asks for a frame at the next refresh of the display. `soon`: for
    /// a key, the frame does not wait for the refresh
    /// (`NativeRenderLoop.requestFrame`).
    private func setNeedsDraw(soon: Bool = false) {
        guard hasPageToDraw else { return }
        // A view in a window that does not show gave its drawables back
        // (`windowOcclusionChanged`), and a frame would make them again:
        // it is drawn when the window shows.
        if window != nil, !windowShows {
            drawWhenShown = true
            return
        }
        renderLoop.requestFrame(at: scrollY, soon: soon)
        // The draw can show a picture that moves.
        imageAnimator.play()
    }

    /// After a frame that was a step of a key scroll or that made the page
    /// taller, on the main thread.
    private func frameDidDraw(_ step: NativeRenderLoop.ScrollStep?) {
        // A draw lays out the parts of the page that it shows first. The
        // main thread reads the range of the page itself: one sent from
        // the render thread can come after a newer one. Before the step
        // of a scroll, which must be inside that range.
        updatePageArea()
        // This frame is one whose layout changed (or a step of a scroll):
        // a heading of a part that had no records has its place now, so
        // the heading that the reader is in can be another one.
        scrollDidChange?()
        // The body of an alert that slides moves the page below it in
        // each frame: the check boxes and the scroll views of code go
        // with it. (The frame after the slide is one of a new layout.)
        if mdcore_animates(ctx) {
            taskBoxRange = nil
            updateTaskCheckBoxes()
            codeScrollerRange = nil
            updateCodeScrollers()
            // And another place of the page is under the pointer.
            updatePointerShape()
        }
        // And a picture that moves can be in the view now.
        imageAnimator.play()
        // Not for a scroll that the reader took over or that another key
        // press replaced meanwhile: its last frames can come late.
        if let step, step.scroll == scrollAnimation?.scroll {
            followsRenderLoop = true
            scroll(toY: step.y)
            followsRenderLoop = false
            if step.isLast {
                scrollAnimation = nil
                // A frame that the main thread drew meanwhile (a new size)
                // had the offset before this step. Draw the end again.
                setNeedsDraw()
            }
            // The page can have become shorter under the scroll (a new
            // size, a zoom), so the frame is past the end. Draw it where
            // the scroll view could go.
            if abs(scrollY - step.y) > 0.5 { endScrollAnimation() }
        }
    }

    /// Scrolls to an offset over a short time, as the system's views do
    /// for the keyboard. The render loop moves the page, one step for each
    /// frame, and the scroll view follows.
    /// `toFixedPlace`: to the top or the end of the document, which must
    /// be the top or the end when the scroll gets there.
    private func animateScroll(toY y: CGFloat, toFixedPlace: Bool = false) {
        let target = clamped(y)
        // The new place replaces the one a scroll in progress went to.
        endScrollAnimation()
        guard abs(target - scrollY) > 1 else { return scroll(toY: target) }
        scrollAnimation = (renderLoop.animateScroll(from: scrollY, to: target, toFixedPlace: toFixedPlace), target)
    }

    private func endScrollAnimation() {
        guard scrollAnimation != nil else { return }
        scrollAnimation = nil
        // The loop can have drawn a step that the scroll view never took.
        // The scroll view goes there: a frame at its own offset would be a
        // step back on the screen, for each repeat of a key that scrolls.
        guard let drawn = renderLoop.cancelScrollAnimation() else { return setNeedsDraw() }
        followsRenderLoop = true
        scroll(toY: drawn)
        followsRenderLoop = false
        // The scroll view could not go there (the page became shorter):
        // the frame for where it is.
        if abs(drawn - scrollY) > 0.5 { setNeedsDraw() }
    }

    /// The offset that the view scrolls to, when it is on its way there.
    private var scrollTarget: CGFloat { scrollAnimation?.target ?? scrollY }

    @objc private func userWillScroll() {
        endScrollAnimation()
        hideNoteBubble()
    }

    /// Where the reader was before a click on a footnote number, by the
    /// number of the footnote: the offset that a click on the mark of its
    /// text goes back to.
    private var noteReturns: [Int: CGFloat] = [:]

    /// Scrolls to an offset, kept inside the page.
    private func scroll(toY y: CGFloat) {
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: clamped(y)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Lets the overlay scroll bars show at the next scroll, for a page
    /// that is taller than the view now. After each scroll of the view,
    /// also one by the app (a new `topInset`), the system counts the bars
    /// as shown for 0.5 s; on a page with nothing to scroll none shows.
    /// A scroll by the reader that starts in that time then shows no bar
    /// until it ends. A new style makes the state of the bars again. The
    /// bars of the other style show at all times.
    private func resetOverlayScrollers() {
        guard scrollView.scrollerStyle == .overlay else { return }
        scrollView.scrollerStyle = .legacy
        scrollView.scrollerStyle = .overlay
    }

    /// Gives the scroll view's page the range that the page has in the
    /// core: its top and its height. The two change when the core lays
    /// out a part whose height was estimated. The top is not 0 then; the
    /// offsets of the text that shows stay as they are.
    private func updatePageArea() {
        var top = 0.0, height = 0.0
        let revision = mdcore_page_area(ctx, &top, &height)
        // Not wider than the visible part: a wider page could move sideways.
        // Not lower than the visible part either: the page takes the clicks,
        // and one under the text (in an empty document, under nothing) puts
        // the caret at the end of the text. As high as the view, it adds no
        // room to scroll.
        let visible = scrollView.contentView.bounds.height - scrollView.contentInsets.top - scrollView.contentInsets.bottom
        let frame = NSRect(x: 0, y: top, width: pageWidth, height: max(height, visible, 1))
        // What is at a place of the page is the same while the layout and
        // the page area are: this runs after each key, each step of a
        // scroll, and each new layout, and most of them change neither.
        let frameChanged = page.frame != frame
        let moved = revision != layoutRevision || frameChanged
        layoutRevision = revision
        if frameChanged {
            let couldScroll = page.frame.height > visible
            page.frame = frame
            // A height in the page area is a height of the core's page,
            // for the check boxes and the pointer.
            page.setBoundsOrigin(frame.origin)
            if !couldScroll, frame.height > visible { resetOverlayScrollers() }
        }
        if moved {
            // A new layout can have met images whose pictures it does
            // not know.
            loadWantedImages()
            followEditedImage()
            followFrontValue()
            followFrontDisclosure()
            updateTaskCheckBoxes()
            updateCodeScrollers()
            // The block of the pills has another frame after a new size,
            // zoom, or theme.
            followPills()
            // The places that the controls of a table have are old: the
            // look at the pointer that follows asks the core again.
            tableHandles?.layoutChanged()
                // After each layout and each frame that laid out more: other
            // text can be under a pointer that did not move.
            updatePointerShape()
        }
        // The caret is where the layout has its text, and it moves with
        // no new layout too. So does the text of an input method that is
        // not final, which ends at the caret: the input method asks for
        // its place again.
        if isEditable { updateCaretIndicator() }
        if markedText != nil { inputContext?.invalidateCharacterCoordinates() }
        // A client of accessibility that asked hears of a new document
        // (in Edit Mode: `updateCaretIndicator` above).
        accessibility?.noteChanges()
    }

    /// The zoom of the document: the text size is the body size times this.
    var textZoom = TextSizeSetting.currentZoom {
        didSet { if textZoom != oldValue { applyStyle() } }
    }

    /// A pinch on the page asks the owner for this zoom, as ⌘+ and ⌘−
    /// do: the owner keeps the limits, sets `textZoom`, and tells the
    /// toolbar. `ended` comes once, at the end of a pinch that changed
    /// the zoom: the owner saves it then, not at each step.
    var pinchZoomed: ((_ zoom: CGFloat, _ ended: Bool) -> Void)?
    /// The zoom at the start of the pinch under way; nil with none.
    private var pinchStartZoom: CGFloat?
    /// The sum of the magnifications of the pinch under way.
    private var pinchMagnification: CGFloat = 0
    /// The zoom of the last events of the pinch, for the next frame.
    private var pinchTarget: CGFloat?
    /// Gives `pinchTarget` to the owner at the next refresh of the screen.
    private var pinchLink: CADisplayLink?

    /// What a pinch gesture zooms: one diagram (its block, and its frame
    /// at the begin) or the page. `nothing`: the gesture of a diagram whose
    /// block number a new text or an edit can have given another block
    /// (`releaseFigurePinch`); the rest of the gesture zooms nothing.
    enum PinchOwner: Equatable {
        case page
        case figure(block: Int, frame: NSRect)
        case nothing
    }
    /// The owner of the pinch gesture under way; nil with none, or while
    /// it is not decided yet.
    private(set) var pinchOwner: PinchOwner?
    /// The sum of the magnifications of a gesture with no owner yet (the
    /// core was busy at its begin): the owner gets them when it is known.
    private var pinchUndecided: CGFloat = 0

    /// A pinch on the page is under way.
    var isPinchingPage: Bool { pinchOwner == .page }

    /// A pinch gesture, from `PageArea.magnify` (also through the pills,
    /// `BlockGlassHUD.magnifyTarget`). Its owner is decided once, at the
    /// begin: a diagram under the pointer then, else the page. It keeps
    /// the gesture until the end, a cancel, or `endPinch`: a gesture of a
    /// diagram never changes the zoom of the page, also when the pointer
    /// leaves the diagram, and one of the page never zooms a diagram.
    /// The web view gives the rest of a gesture to what is under the
    /// pointer (WebKit sends each event to the element under it); the
    /// native page keeps the owner.
    ///
    /// When the core is busy at the begin (it works on a frame, and the
    /// lookup does not wait) and the diagram whose pills show does not
    /// hold the point, the next event of the gesture decides.
    func pinch(phase: NSEvent.Phase, magnification: CGFloat, at point: NSPoint) {
        // A new gesture: one before it whose end went to another view
        // does not keep its owner.
        if phase.contains(.began) { endPinch() }
        // An event with no phase is a pinch of its own.
        let ends = phase.isEmpty || phase.contains(.ended) || phase.contains(.cancelled)
        var magnification = magnification.isFinite ? magnification : 0
        if pinchOwner == nil {
            pinchUndecided += magnification
            switch figureTarget(at: point) {
            case let .found(figure):
                pinchOwner = .figure(block: figure.block,
                                     frame: NSRect(x: figure.x, y: figure.y, width: figure.width, height: figure.height))
            case .none:
                pinchOwner = .page
            case .busy:
                if ends { endPinch() }
                return
            }
            magnification = pinchUndecided
            pinchUndecided = 0
        }
        switch pinchOwner {
        case let .figure(block, frame):
            // At the pointer, kept in the frame: a pointer that left the
            // diagram does not throw its drawing away from the frame.
            let at = NSPoint(x: min(max(point.x, frame.minX), frame.maxX),
                             y: min(max(point.y, frame.minY), frame.maxY))
            if magnification != 0 { zoomFigure(block, by: exp(magnification), at: at) }
            if ends { endPinch() }
        case .page:
            pinchPage(magnification: magnification, ends: ends)
        case .nothing:
            if ends { endPinch() }
        case nil:
            break
        }
    }

    /// The pinch of a diagram under way holds its block number, which a
    /// new text (`open`) or an edit (`didEdit`) can give another block:
    /// the rest of the gesture zooms nothing. Neither the page nor
    /// another diagram takes it, as an owner is kept to the end.
    private func releaseFigurePinch() {
        if case .figure = pinchOwner { pinchOwner = .nothing }
    }

    /// A pinch zooms the page, with the rule of the web view
    /// (`MarkdownWebView.magnifyPreview`): the zoom is the one at the start
    /// times 1 plus the sum of the magnifications. The core keeps the
    /// reader's line in its place (`restore_place`).
    ///
    /// A new zoom costs a layout and a frame that waits (about 12 ms for
    /// `samples/full.md`), more than the time between two events. So the
    /// events of one refresh of the screen give one zoom: the last one.
    private func pinchPage(magnification: CGFloat, ends: Bool) {
        if pinchStartZoom == nil {
            pinchStartZoom = textZoom
            pinchMagnification = 0
        }
        if magnification != 0, let start = pinchStartZoom {
            pinchMagnification += magnification
            pinchTarget = start * max(0.1, 1 + pinchMagnification)
            if pinchLink == nil {
                pinchLink = displayLink(target: self, selector: #selector(pinchFrame))
                pinchLink?.add(to: .main, forMode: .common)
            }
            pinchLink?.isPaused = false
        }
        if ends { endPinch() }
    }

    /// Ends the pinch gesture under way, if any, and forgets its owner.
    /// A pinch of the page gives its last zoom now, and the owner saves it
    /// when it changed. Also for a gesture whose end went to another
    /// view, or that is under way when the view leaves its window: else
    /// the next gesture keeps the old owner, and the zoom is never saved.
    func endPinch() {
        pinchOwner = nil
        pinchUndecided = 0
        guard pinchStartZoom != nil else { return }
        pinchFrame()
        let changed = pinchMagnification != 0
        pinchStartZoom = nil
        pinchMagnification = 0
        if changed { pinchZoomed?(textZoom, true) }
    }

    /// The link holds this view, so it goes when the view leaves its
    /// window; between two pinches it is paused.
    private func endPinchLink() {
        pinchLink?.invalidate()
        pinchLink = nil
    }

    @objc private func pinchFrame() {
        pinchLink?.isPaused = true
        guard let zoom = pinchTarget else { return }
        pinchTarget = nil
        pinchZoomed?(zoom, false)
        // The layout of the new style now, in this refresh.
        layoutSubtreeIfNeeded()
    }

    /// The text has all of the width of the view, whatever the width of
    /// the text in the settings is: a window of one table. The room above
    /// the first block is then the room at its sides, and the scroller of
    /// a table that scrolls sideways is at the bottom of the view.
    var fillsWidth = false {
        didSet { if fillsWidth != oldValue { applyStyle() } }
    }

    /// Reads the reader settings and the theme again and shows the document
    /// with them. For a change of a setting, the theme, or the appearance.
    ///
    /// The style and its frame come in the next layout, once for all the
    /// changes of this turn: a theme changes the colors, the font, the
    /// layout settings, and the appearance one at a time, and a third
    /// frame in the same turn waits a second for a drawable.
    func applyStyle() {
        // The field of a value of front matter has the font, the colors,
        // and the sizes of the style that it opened with.
        endFrontValue(commit: true)
        styleIsStale = true
        needsLayout = true
    }

    /// A style that `applyStyle` asked for and the core does not have yet.
    /// The core gets it right before the frame of its layout (`relayout`):
    /// a new style empties the core's page, and a callback before that
    /// frame would read the empty page.
    private var styleIsStale = false
    private var showsReleaseNotes = false

    /// The style that the core has, for a control of the host on the
    /// page that looks as the text under it (the field of a label).
    private var coreStyle: NativeRendererStyle?

    private func giveStyleToCore() {
        let style = NativeRendererStyle(appearance: effectiveAppearance, zoom: textZoom, width: fillsWidth ? .fillsWidth : .column,
                                        releaseNotes: showsReleaseNotes)
        style.apply(to: ctx)
        coreStyle = style
        // The scroll view paints the page color. The system makes its edge
        // under the toolbar from that background: with none (the Metal
        // layer is transparent), the header is a plain color with no blur
        // of the page when the tab bar shows.
        let scheme: ThemeColorScheme = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .dark : .light
        scrollView.backgroundColor = ThemeColorsSetting.current.color(.windowBackground, scheme)
            ?? ThemeColorsSetting.defaultColor(.windowBackground, scheme)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyStyle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        // No frame may run when the core goes away.
        renderLoop.stop()
        // And no draw of a figure: one that runs ends after the figure
        // that it draws.
        figureDrawer.close()
        // And no load of a picture for a page that is gone.
        Task { [imageStore] in await imageStore.close() }
        // And no parse of the rest of a large document: the core goes
        // after it, with no wait of this thread. The core takes this call
        // from any thread.
        nonisolated(unsafe) let ctx = ctx
        if let restLoad {
            restLoad.notify(queue: .global()) { mdcore_destroy(ctx) }
        } else {
            mdcore_destroy(ctx)
        }
    }

    // MARK: - A large document in two steps

    /// The parse of all of a large document on a thread of its own, after
    /// its first part is on the page (`StagedOpen`). Nil when the core has
    /// all of the document. Read in `deinit`, which is why it is unsafe.
    nonisolated(unsafe) private var restLoad: DispatchGroup?

    /// True while the core has only the first part of the document.
    var isLoadingRest: Bool { restLoad != nil }

    /// The core has all of a document that opened in two steps. What the
    /// owner read from the first part (the outline) is of a part only.
    var documentDidLoadRest: (() -> Void)?

    /// Gives the core a text, or its first bytes.
    nonisolated static func give(_ text: inout String, upTo end: Int? = nil, to ctx: UnsafeMutableRawPointer?) {
        text.withUTF8 { utf8 in
            utf8.withMemoryRebound(to: CChar.self) { mdcore_set_markdown(ctx, $0.baseAddress, end ?? $0.count) }
        }
    }

    /// Gives the core all of a document whose first part it shows. The
    /// core takes a new text from any thread: it parses with no wait of a
    /// frame, and then changes the document in place, so the page that
    /// shows keeps its layout. The core holds its lock for the source for
    /// all of that parse, so a call that reads or changes the source
    /// waits for it there; `finishLoading` is for the moment before the
    /// thread has that lock, and for what must come after the load.
    private func loadRest(of markdown: String) {
        let group = DispatchGroup()
        restLoad = group
        // Nothing of the view on that thread but the core: the last
        // reference to the view must not be let go there. The view lets
        // the core go only after this work (`deinit`).
        nonisolated(unsafe) let ctx = ctx
        DispatchQueue.global(qos: .userInitiated).async(group: group) { @Sendable in
            var text = markdown
            Self.give(&text, to: ctx)
        }
        group.notify(queue: .main) { [weak self] in
            MainActor.assumeIsolated { self?.restDidLoad(group) }
        }
    }

    /// Waits until the core has all of the document. Each thing that reads
    /// or changes more than the page that shows calls this first: a key, a
    /// click, a copy, the text for a save, a new document, Edit Mode. So
    /// no change is made to a part of the document, and no part is saved
    /// as the document. The wait is the rest of one parse, one time.
    /// `tellsOwner`: false when another text comes right after, so the
    /// owner makes nothing of this one.
    fileprivate func finishLoading(tellsOwner: Bool = true) {
        guard let group = restLoad else { return }
        group.wait()
        restDidLoad(group, tellsOwner: tellsOwner)
    }

    private func restDidLoad(_ group: DispatchGroup, tellsOwner: Bool = true) {
        // Not a second time: `finishLoading` did this already, and a newer
        // load can be there now.
        guard restLoad === group else { return }
        restLoad = nil
        // The page is as high as all of the document now, and the check
        // boxes of the tasks are of the new layout.
        taskBoxRange = nil
        updatePageArea()
        setNeedsDraw()
        // The matches of a search that is open are of all of the text now.
        noteFindCount()
        if tellsOwner { documentDidLoadRest?() }
    }

    /// A click on the check box of a task item: the source line of its
    /// "[ ]" (from 1) and the state it got. The view shows the new state
    /// already; the owner changes the source and saves it.
    var taskCheckboxToggled: ((_ line: Int, _ checked: Bool) -> Void)?
    /// The reader changed the document with a control of the page in
    /// Read mode (the language of a code block): the text of the
    /// document now, which the owner saves. The view shows it already.
    var documentChangedInReadMode: ((_ markdown: String) -> Void)?

    // MARK: Edit mode

    /// Edit mode: a click puts a caret in the text, and the view takes
    /// the keys. The document is the one that the view shows; no second
    /// view comes in, so the reader stays at their place.
    var isEditable = false {
        didSet {
            guard isEditable != oldValue else { return }
            markedText = nil
            // The controls of a table are of the mode of before: they come
            // again with the next look at the pointer.
            tableHandles?.hide()
            discardImagePopover()
            discardLanguagePopover()
            endFrontValue(commit: false)
            if isEditable {
                // An editor is of all of the document: its outline too,
                // which the owner makes from the editor from here on.
                finishLoading()
                // The system's caret shows where the core's caret is.
                mdcore_caret_show(ctx, false)
                if caretIndicator.superview == nil { page.addSubview(caretIndicator) }
            } else {
                clearCaret()
                setNeedsDraw()
            }
            updatePageArea()
            updateCaretIndicator()
            noteFormatting()
            applySourceMode()
            // The page is another kind of element now (`PageArea`): a
            // client reads the focus again.
            if NSWorkspace.shared.isVoiceOverEnabled {
                NSAccessibility.post(element: page, notification: .focusedUIElementChanged)
            }
        }
    }

    // MARK: Source mode

    /// Shows the Markdown source or the page, as the setting says: the
    /// source shows in Edit mode only, as in the web editor.
    func applySourceMode() {
        showsSource = isEditable && appParts?.editorShowsSource == true
    }

    /// The view shows the Markdown source as plain text, not the page.
    /// The document and its steps of Undo are the same ones, and the text
    /// at the top of the view stays there.
    private var showsSource = false {
        didSet {
            guard showsSource != oldValue else { return }
            // The controls of the host are of the page of before.
            tableHandles?.hide()
            discardImagePopover()
            discardLanguagePopover()
            endFrontValue(commit: true)
            let on = showsSource
            // The text of an input method that is not final was for
            // the view of before.
            markedText = nil
            inputContext?.discardMarkedText()
            // The core takes the caret and the selection with it: they
            // are offsets of the same source in the two views.
            if hasPageToDraw {
                drawNewPage { [ctx] in mdcore_set_source_mode(ctx, on) }
            } else {
                mdcore_set_source_mode(ctx, on)
            }
            // A view that had no caret gets one, as at the start of
            // Edit mode.
            placeCaretInView()
            // The bar shows the style at the caret, and the source has
            // no styles.
            noteFormatting()
            updateCaretIndicator()
            // A search that is on has the matches of the other view now.
            noteFindCount()
        }
    }

    /// Puts the caret at the start of the first text that shows, when the
    /// view has none: Edit mode starts with a place to type, with no click
    /// first. The page does not scroll for a place that shows.
    func placeCaretInView() {
        guard isEditable, !hasCaret, hasDocument else { return }
        // A view with no size has no layout to put a caret in: the caret
        // comes with the first layout (`relayout`).
        firstCaretWaits = !hasPageToDraw
        guard hasPageToDraw else { return }
        // A keyboard scroll on its way stops here: the caret goes into the
        // view that shows, and the page must not move on from it.
        endScrollAnimation()
        // With the room that a caret keeps to the edges of the view
        // (`keepCaretInView`), or the first key moves the page. Not at
        // the top of the document, where the page cannot move up.
        let shown = visiblePageRange
        let top = shown.lowerBound + (scrollY > topScrollY ? Self.caretRoom : 0)
        let bottom = max(top, shown.upperBound - Self.caretRoom)
        guard mdcore_caret_set_in(ctx, top, bottom) else { return }
        caretWasSet()
        // For a caret out of that range: no line of text is all in it
        // (one tall thing fills the view), so the page goes to the caret.
        keepCaretInView()
        updateCaretIndicator()
        setNeedsDraw()
    }

    /// A start of Edit mode found a view with no size, so its caret waits
    /// for a layout.
    private var firstCaretWaits = false

    /// The room that the caret keeps to the top and the bottom of the view.
    private static let caretRoom: CGFloat = 24

    /// The part of the page that shows under the top inset, in the space
    /// of the page.
    private var visiblePageRange: ClosedRange<CGFloat> {
        let top = scrollY + scrollView.contentInsets.top
        return top...max(top, scrollY + scrollView.contentView.bounds.height)
    }

    /// Puts the caret at the text of a point of the page. False where the
    /// source has no room for text (a table cell with no text): the caret
    /// then stays where it was.
    private func takeCaret(at point: NSPoint) -> Bool {
        guard mdcore_caret_set(ctx, point.x, point.y) else { return false }
        caretWasSet()
        return true
    }

    /// The view has a caret at a new place: text that an input method
    /// did not make final was for the place before.
    private func caretWasSet() {
        hasCaret = true
        markedText = nil
        inputContext?.discardMarkedText()
        noteFormatting()
    }

    private func clearCaret() {
        hasCaret = false
        firstCaretWaits = false
        mdcore_caret_clear(ctx)
    }

    /// The reader changed the text (`DocumentEditor`).
    var contentDidChange: (() -> Void)?
    /// The style of the text at the caret changed (`FormattingEditor`).
    var formattingDidChange: ((Int, Set<String>, String?) -> Void)? {
        didSet {
            shownFormatting = nil
            noteFormatting()
        }
    }
    /// What `formattingDidChange` said last.
    fileprivate var shownFormatting: mdcore_formatting?
    /// The reader pressed Escape in Edit mode (`DocumentEditor`).
    var cancelRequested: (() -> Void)?
    /// The view has a caret: from the start of Edit mode
    /// (`placeCaretInView`) or from a click.
    private var hasCaret = false
    /// The view that shows the system's Translate panel while it is open.
    fileprivate var translationHost: NSView?
    /// The source that Writing Tools works on in Edit Mode: the
    /// identifier of its context, the text, and the offset where it
    /// starts (`mdcore_selection_part`).
    fileprivate var writingToolsSource: (id: UUID, text: String, start: Int)?
    /// The source that a service got in Edit Mode, which its text takes
    /// the place of.
    fileprivate var servicePart: (text: String, start: Int)?
    /// What the core knows of the keys (`mdcore_set_focused`); it starts
    /// with true.
    fileprivate var coreHasKeys = true
    /// The text of an input method that is not final yet: where it is in
    /// the source of the document, in bytes, and the text itself, which
    /// the system's text input counts in UTF-16 units. The next form of
    /// it, or the final text, takes its place.
    /// `lead`: the bytes that the core put before the text, if any (the
    /// first line of code in a fence with no line). They go with the
    /// text when the input method takes all of it back.
    private var markedText: (start: Int, length: Int, text: String, selection: NSRange, lead: Int)?
    /// The caret that the reader sees: the system's own, which blinks as
    /// the system's settings say. It is on the page, at the place that
    /// the core gives.
    private let caretIndicator: NSTextInsertionIndicator = {
        let indicator = NSTextInsertionIndicator(frame: .zero)
        indicator.displayMode = .hidden
        return indicator
    }()

    /// The check boxes of the tasks in view: the system's own buttons, as
    /// subviews of the page, so they scroll with it. The core leaves their
    /// places empty and says where they are. Only the tasks near the view
    /// have a button, by the source line of the task: a task keeps its
    /// button while it is near the view, so the button does not change
    /// its state (which the system animates) when the page moves.
    private var taskCheckBoxes: [Int: TaskCheckBox] = [:]
    /// Buttons that no task has now, to use again. Hidden after a pass.
    private var spareTaskCheckBoxes: [TaskCheckBox] = []
    /// The size that the system gives a check box, and the box in it. The
    /// same for each one, and slow to ask for: the system's check box
    /// answers through its own view tree.
    private lazy var taskCheckBoxShape: (size: NSSize, box: NSRect) = {
        let button = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        button.sizeToFit()
        let size = button.bounds.size
        return (size, button.cell?.imageRect(forBounds: NSRect(origin: .zero, size: size)) ?? NSRect(origin: .zero, size: size))
    }()
    /// The range of the page that has its check boxes, and the layout
    /// that the core gave them for (`layoutRevision`). Nil: ask again.
    private var taskBoxRange: (top: CGFloat, bottom: CGFloat, revision: Int)?

    // MARK: - Images

    /// In Edit mode: the reader chooses another file for an image. The
    /// owner shows the file chooser, saves a copy of the file beside the
    /// document, and gives the address of the copy for the Markdown, or
    /// `nil` when the reader chose none. `nil` here: the document has no
    /// place for a file.
    var imageFileChooser: ((@escaping (String?) -> Void) -> Void)?
    /// In Edit mode: the reader pastes or drops pictures. The owner saves
    /// the picture of the pasteboard, or each image file of it, beside
    /// the document, as the web editor does, and gives the Markdown of
    /// each image to its second input, which says if the page took them
    /// (the owner removes the files of images that it did not take).
    /// `nil` here: a paste is text only.
    var pastedImageSaver: ((NSPasteboard, @escaping ([String]) -> Bool) -> Void)?
    /// A drag over the page has a picture that the page takes.
    private var dragHasImage = false
    /// The image that the popover is for, with its Markdown as the
    /// document has it now.
    fileprivate var editedImage: PageImage?
    /// The picture that the system's preview panel shows: its file, and
    /// its place on the page.
    fileprivate var previewedImage: (file: URL, frame: NSRect)?
    fileprivate var imagePopover: NSPopover?
    /// The field over a value of front matter that the reader changes,
    /// the number of that value (`mdcore_front_value_of`), and how high
    /// the row of the value was with no field.
    /// `entry`: the number of the value's entry, which stays when the
    /// value gets another index. `commits`: how many times the typed
    /// value went into the document while the field is open. `typed`:
    /// the value had no quotes when the field got its text, so the text
    /// has no escapes, also after a change gave the value quotes.
    /// `adding`: the field is the key of a new entry in an empty row
    /// below the entry `entry`, whose value is `index`
    /// (`mdcore_front_adding`); `commits` then counts the fetches whose
    /// text had the entry (`sourceTextWithFrontKey`).
    fileprivate var frontField: (field: FrontTagsView, index: Int, rowHeight: CGFloat, entry: Int, commits: Int, typed: Bool,
                                 adding: Bool)?
    /// The control that closes the panel of front matter to its first
    /// row, and opens it.
    fileprivate var frontDisclosure: NSButton?
    fileprivate static let frontClosedKey = "MarkdownPreview.frontMatterClosed"
    /// This page shows its front matter closed to its first row: what it
    /// gave the core last (`mdcore_set_front_closed`). Kept here, as the
    /// core gives no panel while the source shows.
    private var frontClosed = false
    fileprivate var imageRing: NSView?

    /// The folder of the document: an image with a relative address is a
    /// file in it. Set before the document is opened. `nil` for a
    /// document with no file, which has no pictures.
    /// False for the page of a window of one table: it has no Expand
    /// Table, as the table is at the width of the window already.
    var expandsTables = true

    /// The parts of the app around the page. Nil in a host with no menu
    /// bar and no windows of its own (a Quick Look preview): a diagram
    /// has no button for a window of its own there.
    private var appParts: NativeRendererAppParts? { NSApp.delegate as? NativeRendererAppParts }

    /// A table opens in a window of its own: the page has the pill of a
    /// table (Copy and Expand Table), and the host has such windows.
    var canExpandTables: Bool { expandsTables && appParts != nil }

    /// Loads a picture of the web: all of it, or its first bytes. A host
    /// with no network of its own gives another way (the service of a
    /// Quick Look preview). Set before the document is opened.
    var webPictureLoader: NativeImageStore.WebLoader = WebPictureDownload.load {
        didSet { imagesAreOfAnotherFolder = true }
    }

    /// The Markdown file of the page, for a window of one of its tables:
    /// a link there to a place of the document goes to this file.
    var documentURL: URL?
    /// Opens a Markdown file (with a place in it) as a link of the page
    /// does: in its window, or in a new tab (`inNewTab`). False when the
    /// page that opens it is gone.
    var markdownFileOpened: ((_ file: URL, _ inNewTab: Bool) -> Bool)?

    var assetBaseURL: URL? {
        didSet {
            if assetBaseURL != oldValue { imagesAreOfAnotherFolder = true }
        }
    }
    /// Pictures of the web are loaded, in each document. With false, an
    /// image with an address of the web shows as its box. Set before the
    /// document is opened.
    var loadsWebImages = true {
        didSet {
            if loadsWebImages != oldValue { imagesAreOfAnotherFolder = true }
        }
    }
    /// The pictures that the core has are of the folder before.
    private var imagesAreOfAnotherFolder = false
    /// The pictures of the document that shows. Another document, or the
    /// same one in another folder, gets a new store: an answer of the
    /// store before is the answer for another file.
    private var imageStore = NativeImageStore(assetBase: nil, loadsWebImages: true)

    var imageFilesChanged: (@MainActor @Sendable ([String: [AssetFile]], Set<String>) -> ImageWatchRetry?)?

    private struct ImageRead {
        let batch: UUID
        var sizing = true
        var pixels = 0
        var reload = false
    }
    private var imageReads: [String: ImageRead] = [:]
    private var imageEviction: Task<Void, Never>?

    func reloadImages(_ addresses: Set<String>) {
        var ready: [String] = []
        for address in addresses {
            guard let read = imageReads[address] else { continue }
            imageAnimator.stop(address)
            if read.sizing || read.pixels > 0 {
                imageReads[address]?.reload = true
            } else {
                ready.append(address)
            }
        }
        if !ready.isEmpty { loadImageSizes(ready, reload: true) }
    }

    /// The loads of the store before are for a page that shows no more:
    /// they stop.
    private func replaceImageStore(with store: NativeImageStore) {
        let old = imageStore
        imageStore = store
        imageReads = [:]
        imageEviction = nil
        imageAnimator.reset(store: store)
        Task { await old.close() }
    }

    /// After a document was given to the core: with another folder, the
    /// same address is another file.
    private func forgetImagesOfAnotherFolder() {
        guard imagesAreOfAnotherFolder else { return }
        imagesAreOfAnotherFolder = false
        replaceImageStore(with: NativeImageStore(assetBase: assetBaseURL, loadsWebImages: loadsWebImages,
                                                 webLoader: webPictureLoader))
        pendingImageSizes = []
        mdcore_forget_images(ctx)
    }

    /// For a document that stays and whose file is in another folder now
    /// (the reader moved it): its pictures are read again from there.
    func reloadImagesOfAnotherFolder() {
        guard imagesAreOfAnotherFolder, hasDocument else { return }
        forgetImagesOfAnotherFolder()
        setNeedsDraw()
        updatePageArea()
    }

    private func forgetRemovedImages() {
        var length = 0
        var removed = Set<String>()
        while let bytes = mdcore_image_removed(ctx, &length) {
            let address = String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self)
            imageReads[address] = nil
            imageAnimator.stop(address)
            removed.insert(address)
        }
        guard !removed.isEmpty else { return }
        _ = imageFilesChanged?([:], removed)
        pendingImageSizes.removeAll { removed.contains($0.address) }
        imageEviction = Task { [previous = imageEviction, imageStore, removed] in
            await previous?.value
            await imageStore.forget(removed)
        }
    }

    /// Reads what the core asks for of the pictures of its images, off
    /// the main thread, and gives it to the core when it is there: the
    /// sizes of the pictures of files in one call (the images then get
    /// their places in one new layout), the size of each picture of the
    /// web when it comes, and the pixels of each picture.
    private func loadWantedImages() {
        forgetRemovedImages()
        drawWantedFigures()
        var length = 0, pixelWidth = 0, pixelHeight = 0
        var unsized: [String] = []
        let store = imageStore
        while let bytes = mdcore_image_wanted(ctx, &length, &pixelWidth, &pixelHeight) {
            let address = String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self)
            guard pixelWidth > 0, pixelHeight > 0 else {
                unsized.append(address)
                continue
            }
            guard let read = imageReads[address], !read.sizing, !read.reload else { continue }
            let width = pixelWidth, height = pixelHeight
            imageReads[address]?.pixels += 1
            // Of an animation that plays: the picture that it is at.
            let frame = imageAnimator.frame(of: address)
            Task { [weak self] in
                let pixels = await store.pixels(of: address, width: width, height: height, frame: frame)
                guard let self, self.imageReads[address]?.batch == read.batch else { return }
                self.imageReads[address]?.pixels -= 1
                if self.imageReads[address]?.reload == true {
                    if self.imageReads[address]?.pixels == 0 { self.loadImageSizes([address], reload: true) }
                    return
                }
                guard let pixels else { return }
                pixels.give(to: self.ctx, for: address)
                if let animation = pixels.animation { self.imageAnimator.start(address, after: animation.delay) }
                self.setNeedsDraw()
            }
        }
        if !unsized.isEmpty { loadImageSizes(unsized) }
    }

    private func loadImageSizes(_ addresses: [String], reload: Bool = false) {
        let store = imageStore
        let batch = UUID()
        for address in addresses { imageReads[address] = ImageRead(batch: batch) }
        var watch: (@MainActor @Sendable ([String: [AssetFile]]) -> ImageWatchRetry?)?
        if let imageFilesChanged {
            watch = { [weak self] files in
                guard let self else { return nil }
                var current = files
                for key in files.keys where self.imageReads[key]?.batch != batch { current[key] = nil }
                return imageFilesChanged(current, [])
            }
        }
        Task { [weak self, watch, imageEviction] in
            await imageEviction?.value
            let current = addresses.filter { self?.imageReads[$0]?.batch == batch }
            guard !current.isEmpty else { return }
            await store.sizes(of: current, reload: reload, watch: watch) { [weak self] answers in
                guard let self, store === self.imageStore else { return }
                for answer in answers where self.imageReads[answer.address]?.batch == batch {
                    self.pendingImageSizes.append(answer)
                }
                // The answers of one turn of the main thread in one call:
                // the pictures of the web come one at a time, and each
                // call is a new layout.
                guard !self.imageSizesScheduled else { return }
                self.imageSizesScheduled = true
                DispatchQueue.main.async { [weak self] in self?.giveImageSizes() }
            }
        }
    }

    /// The figures of the page (a diagram) whose pixels the core makes
    /// itself (`mdcore_draw_figures`): a few milliseconds each, on a queue
    /// of their own, so the main thread and the frames do not wait for
    /// them; the frame after it shows them.
    private func drawWantedFigures() {
        // One draw on the queue at a time: each frame while figures wait
        // asks, and one draw takes all that wait when it starts.
        guard mdcore_wants_figures(ctx), figureDrawer.queueDraw() else { return }
        let drawer = figureDrawer
        NativeFigureDrawer.queue.async { [weak self] in
            let gave = drawer.draw()
            DispatchQueue.main.async {
                guard let self else { return }
                if gave { self.setNeedsDraw() }
                self.scheduleFigureRetry()
            }
        }
    }

    private var figureDrawer = NativeFigureDrawer(ctx: nil)

    /// The pills of the web page on the block under the pointer: Copy
    /// and Wrap on a code block; the zoom, Copy, and Open in Window on a
    /// diagram. One view for both kinds (`BlockGlassHUD`), made on the
    /// first hover.
    private var blockHUD: BlockGlassHUD?
    /// The block that the pills are on, with its frame in the page's
    /// coordinates (`PillTarget`).
    private var pillTarget: PillTarget?
    /// The diagram that a drag moves (`mdcore_figure_pan`), and where the
    /// pointer was at the last step, in the window: a scroll during the
    /// drag moves the page's coordinates, not the pointer.
    fileprivate var figureDrag: (block: Int, last: NSPoint)?
    /// The column of a table whose edge a drag moves
    /// (`mdcore_table_set_column`): the edge as it was at the press, the
    /// x of the press in the window, and whether the column has the width
    /// of the press (`dragColumn(to:)`).
    fileprivate var columnDrag: (edge: mdcore_table_edge, downX: CGFloat, atStart: Bool)?
    /// The edge of a column that the core shows as a line
    /// (`mdcore_table_edge_show`).
    private struct ColumnEdge: Equatable { let id, column: Int }
    private var shownColumnEdge: ColumnEdge?

    /// The time of the frame that asks again for a figure whose draw gave
    /// no pixels (`mdcore_figures_retry_in`), while one is scheduled.
    private var figureRetryTime: DispatchTime?

    /// A draw of a figure can give no pixels (the system had no memory
    /// for them), and the core waits before it draws it again. Nothing
    /// else asks for a frame on a page that stays, so one frame comes at
    /// that time: it asks for the figure again, and a draw follows
    /// (`drawWantedFigures`). One wait at a time, the earliest.
    ///
    /// `atLeast`: the shortest wait. A figure whose time has come counts
    /// until a frame showed it (the core reads the time of the last
    /// display list), so a look right after the request of that frame
    /// would be a wait of zero again and again until it runs.
    private func scheduleFigureRetry(atLeast minimum: Double = 0) {
        let wait = mdcore_figures_retry_in(ctx)
        guard wait >= 0 else { return }
        let time = DispatchTime.now() + max(wait, minimum)
        if let scheduled = figureRetryTime, scheduled <= time { return }
        figureRetryTime = time
        DispatchQueue.main.asyncAfter(deadline: time) { [weak self] in
            guard let self, self.figureRetryTime == time else { return }
            self.figureRetryTime = nil
            // With no size the view requests no frame, and none asks for
            // the figure: the first frame with a size does, and the draw
            // after it schedules the next wait (`drawWantedFigures`).
            guard self.hasPageToDraw else { return }
            self.setNeedsDraw()
            // A figure that waits longer: its frame comes later. The
            // frame that was just requested runs before this look.
            self.scheduleFigureRetry(atLeast: Self.figureRetryAfterFrame)
        }
    }

    /// The wait for the frame of a retry before the next look at the
    /// figures that wait: many frames of the display.
    private static let figureRetryAfterFrame = 0.1

    /// The pictures of the document that move (`NativeImageAnimator`).
    private let imageAnimator = NativeImageAnimator()

    /// Pictures move only in a window that the reader can see, and not
    /// when the reader asked the system for less motion: the first
    /// picture of each stays then.
    private var imagesMove: Bool {
        hasDocument && windowShows
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// The window is on screen and not covered (not a tab in the back,
    /// not minimized).
    private var windowShows: Bool {
        // The host hides the page when the web page draws the preview.
        if windowIsInAnotherProcess { return window != nil && !isHidden }
        return window?.occlusionState.contains(.visible) == true
    }

    /// True for a view that another process shows (a Quick Look preview):
    /// its own window is never on screen, so it never says that it is
    /// visible.
    var windowIsInAnotherProcess = false

    @objc private func imagesCanMoveChanged() {
        imageAnimator.play()
    }

    @objc private func windowOcclusionChanged() {
        imagesCanMoveChanged()
        // A tab that is not in front, or a window that is covered or
        // minimized, keeps no images of the page. The next frame makes
        // them again.
        if !windowShows {
            renderLoop.releaseDrawables()
        } else if drawWhenShown {
            drawWhenShown = false
            setNeedsDraw()
        }
    }

    /// A frame was asked for while the window did not show.
    private var drawWhenShown = false

    private var pendingImageSizes: [(address: String, size: NativeImageStore.Size?)] = []
    private var imageSizesScheduled = false

    private func giveImageSizes() {
        imageSizesScheduled = false
        forgetRemovedImages()
        var retry: [String] = []
        pendingImageSizes.removeAll { answer in
            imageReads[answer.address]?.sizing = false
            guard imageReads[answer.address]?.reload == true else { return false }
            retry.append(answer.address)
            return true
        }
        if !retry.isEmpty { loadImageSizes(retry, reload: true) }
        let sizes = pendingImageSizes
        pendingImageSizes = []
        guard !sizes.isEmpty else { return }
        Self.give(sizes, to: ctx)
        // The page has another height, and the text below the images
        // another place.
        setNeedsDraw()
        updatePageArea()
    }
    /// Gives the core the sizes of pictures (`nil`: no picture). From any
    /// thread: the core lays out the blocks of the pictures again.
    nonisolated static func give(_ sizes: [(address: String, size: NativeImageStore.Size?)],
                                 to ctx: UnsafeMutableRawPointer?) {
        // The addresses as C strings that live for the call.
        let names = sizes.map { strdup($0.address) }
        defer { names.forEach { free($0) } }
        let answers = zip(sizes, names).map { entry, name in
            mdcore_image_size(address: name, length: entry.address.utf8.count,
                              width: entry.size?.width ?? 0, height: entry.size?.height ?? 0,
                              pixels_wide: entry.size?.pixelsWide ?? 0)
        }
        mdcore_set_image_sizes(ctx, answers, answers.count)
    }

    private var taskBuffer = [mdcore_task](repeating: mdcore_task(), count: 256)

    /// Puts a check box on each task near the visible part of the page.
    /// A scroll step that stays in the part that has its boxes does
    /// nothing: the boxes move with the page.
    private func updateTaskCheckBoxes() {
        let viewHeight = scrollView.contentView.bounds.height
        if let range = taskBoxRange {
            // Room for a quarter of a view more in each direction.
            let covers = scrollY - viewHeight / 4 >= range.top && scrollY + viewHeight * 1.25 <= range.bottom
            // And the layout is the one that the boxes were placed in.
            if covers && range.revision == layoutRevision { return }
        }
        var count = 0
        if hasDocument {
            // A view of room above and below, so a box is there before a
            // scroll shows its place. Not while the window changes its
            // size: each step of that moves every box.
            let room = inLiveResize ? 0 : viewHeight
            let top = scrollY - room
            let bottom = scrollY + viewHeight + room
            count = mdcore_tasks(ctx, top, bottom, &taskBuffer, taskBuffer.count)
            if count > taskBuffer.count {
                taskBuffer = [mdcore_task](repeating: mdcore_task(), count: count)
                count = min(mdcore_tasks(ctx, top, bottom, &taskBuffer, count), count)
            }
            taskBoxRange = (top, bottom, layoutRevision)
        }
        let tasks = taskBuffer[..<count]

        // No animation of a move or of a state that this sets: the box
        // goes with the text, which has none.
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        NSAnimationContext.current.allowsImplicitAnimation = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer {
            CATransaction.commit()
            NSAnimationContext.endGrouping()
        }

        // The buttons of tasks that left go to the tasks that came, and
        // only the ones that are left over get hidden: to hide and to show
        // a button are slow.
        let lines = Set(tasks.map(\.line))
        for (line, button) in taskCheckBoxes where !lines.contains(line) {
            spareTaskCheckBoxes.append(button)
            taskCheckBoxes[line] = nil
        }
        let shape = taskCheckBoxShape
        for task in tasks {
            let button = taskCheckBoxes[task.line] ?? spareTaskCheckBoxes.popLast() ?? {
                let button = TaskCheckBox(checkboxWithTitle: "", target: self, action: #selector(taskCheckBoxClicked))
                button.isEnabled = tasksChange
                button.setFrameSize(shape.size)
                page.addSubview(button)
                return button
            }()
            taskCheckBoxes[task.line] = button
            // The button keeps its own size as its bounds and gets a frame
            // that makes its box as large as the text asks for: AppKit
            // scales the drawing and the pointer with it.
            let zoom = shape.box.width > 0 ? task.size / shape.box.width : 1
            let frame = NSRect(
                x: task.x - shape.box.minX * zoom, y: task.y - shape.box.minY * zoom,
                width: shape.size.width * zoom, height: shape.size.height * zoom
            )
            if button.frame != frame {
                button.frame = frame
                button.bounds = NSRect(origin: .zero, size: shape.size)
            }
            // From the document each time: a click changes the button
            // itself, and the change may not reach the file.
            let state: NSControl.StateValue = task.checked ? .on : .off
            if button.state != state { button.state = state }
            button.tag = task.line
            if button.isHidden { button.isHidden = false }
        }
        for button in spareTaskCheckBoxes where !button.isHidden { button.isHidden = true }
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        // The boxes of the room above and below, which a resize leaves out.
        taskBoxRange = nil
        updateTaskCheckBoxes()
        codeScrollerRange = nil
        updateCodeScrollers()
    }

    /// The text of the document that the core shows now.
    private var shownMarkdown: String?

    @objc private func taskCheckBoxClicked(_ sender: NSButton) {
        // What the reader clicked, before the wait: the end of a load
        // gives each box the state of the document again.
        setTask(line: sender.tag, checked: sender.state == .on)
    }

    /// A task's check box can change the document: not in a preview that
    /// only shows it (Quick Look).
    var tasksChange: Bool { isEditable || taskCheckboxToggled != nil }

    /// Lays out all of a block for an accessibility client, which reads
    /// its lines and their places.
    @discardableResult
    func layOutForAccessibility(_ block: Int) -> Bool {
        guard hasDocument, mdcore_block_lay_out(ctx, block) else { return false }
        updatePageArea()
        return true
    }

    /// Checks or opens the task whose "[ ]" is on a source line (a click
    /// on its box, an accessibility client). False when it did not change.
    @discardableResult
    func setTask(line: Int, checked: Bool) -> Bool {
        guard tasksChange else { return false }
        finishLoading()
        // Each box shows the state of the document after this, also the
        // one that was clicked when the change did not happen.
        defer {
            taskBoxRange = nil
            updateTaskCheckBoxes()
            // A client of accessibility hears the new state of a click.
            accessibility?.noteChanges()
        }
        // The core changes the state of this one task in place: no new
        // parse, no new layout, and the page does not move. The text that
        // the view shows gets the same change, so `open` knows the
        // document that the owner saves and gives back, and does nothing
        // for it.
        if isEditable {
            // In Edit mode the core has the text: the mark changes
            // there, and the owner saves it with the other edits.
            guard mdcore_set_task_checked(ctx, line, checked) else { return false }
            didEdit()
            return true
        }
        var changed = false
        if let shown = shownMarkdown,
           let text = TaskCheckboxSource.settingChecked(checked, onLine: line, in: shown),
           mdcore_set_task_checked(ctx, line, checked) {
            shownMarkdown = text
            changed = true
            setNeedsDraw()
        }
        taskCheckboxToggled?(line, checked)
        return changed
    }

    // MARK: Accessibility

    /// The elements that an accessibility client reads on the page, made
    /// when one first asks (`PageArea`).
    private var accessibility: PageAccessibility?

    fileprivate var pageAccessibility: PageAccessibility {
        if let accessibility { return accessibility }
        let made = PageAccessibility(view: self, page: page)
        accessibility = made
        return made
    }

    /// The text area of Edit Mode for an accessibility client, made when
    /// one first asks (`PageArea`).
    private var sourceAccess: SourceAccessibility?

    fileprivate var sourceAccessibility: SourceAccessibility {
        if let sourceAccess { return sourceAccess }
        let made = SourceAccessibility(view: self, page: page, tree: pageAccessibility)
        sourceAccess = made
        return made
    }

    /// Selects a range of the source (UTF-8 bytes) for an accessibility
    /// client, as a move of the caret does: the page shows the caret.
    func selectSource(from: Int, to: Int) {
        guard isEditable, hasCaret else { return }
        finishLoading()
        guard mdcore_select_range(ctx, from, to) else { return }
        caretWasSet()
        caretDidMove()
        updateCaretIndicator()
    }

    // In Edit Mode the view has the keys, and the page is the text area
    // that a client reads (`PageArea`).
    nonisolated override var accessibilityFocusedUIElement: Any? {
        nonisolated(unsafe) var found: Any?
        MainActor.assumeIsolated {
            found = isEditable ? page : super.accessibilityFocusedUIElement
        }
        return found
    }

    /// Lays out the part of the page that has a block and scrolls to the
    /// block, or a cell of it (-1 for all of it), when it does not show:
    /// an accessibility client goes to it.
    func showBlockForAccessibility(_ block: Int, cell: Int) {
        guard hasDocument, mdcore_block_lay_out(ctx, block) else { return }
        // The page can have another height with that part laid out.
        updatePageArea()
        var frame = mdcore_frame()
        guard mdcore_block_frame(ctx, block, cell, &frame) else { return }
        reveal(top: frame.y, height: frame.height, room: Self.headingRoom)
        revealSideways(block, cell: cell)
        setNeedsDraw()
    }

    /// A table wider than the text moves sideways to a cell, or to the
    /// bytes `from` to `to` of its text (a link in a cell wider than the
    /// text); its scroll view then shows the new place. The columns moved
    /// under the controls of the table: they go, as for a scroll.
    private func revealSideways(_ block: Int, cell: Int, from: Int = -1, to: Int = -1) {
        guard cell >= 0, mdcore_block_reveal_cell(ctx, block, cell, from, to) else { return }
        codeScrollerRange = nil
        updateCodeScrollers()
        tableHandles?.hide()
        updatePointerShape()
    }

    /// Scrolls to a place of the page (a top and a height) when it does not
    /// show all of it, or its top for one higher than the view, with
    /// `room` above it.
    private func reveal(top: CGFloat, height: CGFloat, room: CGFloat) {
        // A scroll that runs would take the place out of the view.
        endScrollAnimation()
        let shown = visiblePageRange
        if top < shown.lowerBound || top + min(height, shown.upperBound - shown.lowerBound) > shown.upperBound {
            scroll(toY: top - topInset - room)
        }
    }

    /// Shows a document. `keepsScroll` is for the same document again (the
    /// text after a click on a task, a file saved by another app): the
    /// reader stays where they are.
    func open(_ markdown: String, keepsScroll: Bool, releaseNotes: Bool = false) {
        // A document whose rest is still parsed gets that text first: the
        // new text must be the last one that the core takes.
        finishLoading(tellsOwner: false)
        // The document that shows already: after a click on a task, the
        // saved text comes back here, and the core has that change.
        if keepsScroll, hasDocument, markdown == shownMarkdown {
            // The same text from another folder has other pictures.
            reloadImagesOfAnotherFolder()
            // A click that changed nothing (the app could not find the
            // task in its text) changed the button itself all the same.
            // The boxes take their state from the document again.
            taskBoxRange = nil
            updateTaskCheckBoxes()
            codeScrollerRange = nil
            updateCodeScrollers()
            return
        }
        shownMarkdown = markdown
        discardImagePopover()
        endFrontValue(commit: false)
        frontClosed = UserDefaults.standard.bool(forKey: Self.frontClosedKey)
        mdcore_set_front_closed(ctx, frontClosed)
        // The number of the block of the popover of a language can be
        // of another block now.
        discardLanguagePopover()
        // The pills hold the number of their block, which can be another
        // block now: they go, also under the pointer, and the next move
        // of the pointer shows the ones of the new block. A drag of a
        // diagram ends, and so does the zoom of a pinch of one.
        hidePills()
        figureDrag = nil
        columnDrag = nil
        // The edge that showed goes in the core too: its table can have
        // other columns now, and the pointer is asked again.
        showColumnEdge(nil)
        releaseFigurePinch()
        // The text changed under the text of an input method that is not
        // final: its range is of the text before.
        if markedText != nil {
            markedText = nil
            inputContext?.discardMarkedText()
        }
        // Another document reads its pictures again, also from the same
        // folder: a file of a picture can be another one by now.
        if !keepsScroll { imagesAreOfAnotherFolder = true }
        var text = markdown
        // One run of bytes for the two steps below: a text that came
        // from Objective-C is made that only one time.
        text.makeContiguousUTF8()
        // Of a large new document only the first part now, so its first
        // page is there at once (`StagedOpen`); all of it right after.
        let firstPart = keepsScroll ? nil : text.withUTF8 { StagedOpen.firstPartEnd($0) } ?? nil
        if releaseNotes != showsReleaseNotes {
            showsReleaseNotes = releaseNotes
            styleIsStale = true
        }
        mdcore_set_release_notes(ctx, releaseNotes)
        Self.give(&text, upTo: firstPart, to: ctx)
        forgetImagesOfAnotherFolder()
        // Another document: Undo has no change of it, also when its text
        // is the same as the one before (two empty files).
        if !keepsScroll {
            mdcore_forget_history(ctx)
            // Its code blocks are new ones: not wrapped, at their start.
            mdcore_forget_code_views(ctx)
        }
        hasDocument = true
        // The text of a footnote can be another text now.
        hideNoteBubble()
        endScrollAnimation()
        // The core changed the document in place: what is the same as
        // before kept its layout, and the reader's place its height. A new
        // document starts at its top, which can be at another height now.
        if !keepsScroll {
            noteReturns.removeAll()
            mdcore_select_none(ctx)
            updatePageArea()
            scroll(toY: topScrollY)
        }
        relayout(force: true)
        // Another document in Edit mode (it started before the document
        // was here): the caret of the text before is no place of this one.
        if !keepsScroll, isEditable {
            clearCaret()
            placeCaretInView()
        }
        // The matches of a search that is open are of the new text.
        noteFindCount()
        if firstPart != nil { loadRest(of: text) }
        #if DEBUG
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.debugFigureControls()
            self?.debugTableControls()
        }
        #endif
    }

    /// Gives the core the view's size and draws. Skips a call that changes
    /// nothing, because one turn can report the same size more than once.
    ///
    /// The offset of the scroll view stays as it is. The core keeps the
    /// first text that the reader sees at its height of the page in the
    /// new layout (a new width, a new style), and the top of the page
    /// where it is for a new document.
    private func relayout(force: Bool = false) {
        // The core needs this layout also when the view has no size now
        // and gets its old size back later.
        if force { laidOutSize = .zero }
        if styleIsStale {
            styleIsStale = false
            giveStyleToCore()
            laidOutSize = .zero
        }
        guard hasPageToDraw else { return }
        let scale = Double(window?.backingScaleFactor ?? 2)
        // The frame is as large as the view; the page is laid out in the
        // part of it beside a scroll bar that takes room.
        let pageWidth = pageWidth
        guard bounds.size != laidOutSize || scale != laidOutScale || pageWidth != laidOutPageWidth else { return }
        laidOutSize = bounds.size
        laidOutScale = scale
        laidOutPageWidth = pageWidth
        let size = bounds.size
        // The new size, then its frame.
        drawNewPage { [ctx] in
            mdcore_set_page_width(ctx, pageWidth)
            mdcore_resize(ctx, size.width, size.height, scale)
        }
        if firstCaretWaits { placeCaretInView() }
    }

    /// Draws the frame of a page that `change` gives another layout (a
    /// new size, the source in the place of the page), with the frame
    /// and the scroll view at the same offset.
    private func drawNewPage(_ change: @escaping () -> Void) {
        // A key scroll in progress goes to an offset of the layout before:
        // it ends where it is. The places that the reader came to a
        // footnote from are heights of that layout too: a click on the
        // mark of the footnote goes to its first reference then.
        endScrollAnimation()
        noteReturns.removeAll()
        let offset = scrollY
        let topInset = topInset
        let bottomInset = bottomInset
        let viewHeight = scrollView.contentView.bounds.height
        drawNow { [ctx] in
            change()
            // Not past an end of the new page, where the scroll view
            // cannot go: the frame must be the one that stays.
            var top = 0.0, height = 0.0
            _ = mdcore_page_area(ctx, &top, &height)
            return Self.clamped(offset, top: top, height: height, inset: topInset, viewHeight: viewHeight,
                                bottom: bottomInset)
        }
    }

    /// Draws a frame now and waits for it: the first frame of a document,
    /// and a frame for a new size, which must be there with the window's.
    /// `before` runs ahead of the frame, and can give the offset to draw
    /// at; the scroll view then goes there too.
    private func drawNow(before: (() -> Double?)? = nil) {
        guard hasPageToDraw else { return }
        // Also for a view that never scrolled.
        mdcore_note_scroll(ctx, scrollY)
        let drawn = renderLoop.frameNow(at: scrollY, before: before)
        // Also takes the check boxes again, when the layout is a new one.
        updatePageArea()
        if abs(drawn - scrollY) > 0.01 {
            // That frame is drawn already.
            followsRenderLoop = true
            scroll(toY: drawn)
            followsRenderLoop = false
            // The scroll view could not go there (the end of the page):
            // the frame for where it is.
            if abs(drawn - scrollY) > 0.5 { setNeedsDraw() }
        }
    }

    /// Nothing: the layer of this view is empty, and `wantsUpdateLayer`
    /// keeps AppKit from giving it a bitmap. A frame comes from the render
    /// loop and from a new size (`relayout`), not from here: the system
    /// asks a plain layer to show itself at each step of the change to
    /// full screen and back, and a frame that is drawn then waits for a
    /// drawable of a window that is not on the screen, which held the
    /// window for most of a second.
    override func updateLayer() {}

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        placeCanvas()
        relayout()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        relayout()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            endScrollAnimation()
            endPinch()
            endPinchLink()
            if Self.speaker === self { stopSpeaking(nil) }
        }
        // Scrolls over a code block go one way or the other only while the
        // view is in a window.
        if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        scrollMonitor = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            // nil from `noteScroll` takes the event (a zoom of a diagram):
            // the page must not scroll with it.
            guard let self else { return event }
            return self.noteScroll(event)
        }
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeScreenNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(
                self, selector: #selector(windowDidBecomeKey),
                name: NSWindow.didBecomeKeyNotification, object: window
            )
            // The caret shows only in the window that takes the keys.
            NotificationCenter.default.addObserver(
                self, selector: #selector(windowDidResignKey),
                name: NSWindow.didResignKeyNotification, object: window
            )
            NotificationCenter.default.addObserver(
                self, selector: #selector(followDisplay),
                name: NSWindow.didChangeScreenNotification, object: window
            )
            // The pictures that move stop in a window that does not show,
            // and its drawables go back to the system.
            NotificationCenter.default.addObserver(
                self, selector: #selector(windowOcclusionChanged),
                name: NSWindow.didChangeOcclusionStateNotification, object: window
            )
        }
        followDisplay()
        relayout()
    }

    /// The render loop's clock runs at the refresh rate of one display.
    @objc private func followDisplay() {
        guard let number = window?.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return }
        renderLoop.setDisplay(CGDirectDisplayID(number.uint32Value))
    }

    // MARK: Input

    /// Shows the cursor for the place of the pointer. The core decides
    /// the shape, and the scroll view shows it as the cursor of its
    /// document, which is the system's way for a scrolled page. The one
    /// cursor set by hand is the arrow when the pointer goes out of the
    /// page (`dropPageCursor`).
    func updatePointerShape() {
        guard let window, window.isKeyWindow else { return }
        let point = page.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        // Only for a pointer on the part of the page that shows below the
        // toolbar: the cursor of the document is for all of the scroll
        // view, also for the strip that the toolbar covers.
        var shown = scrollView.contentView.bounds
        shown.origin.y += topInset
        shown.size.height -= topInset
        var cursor = NSCursor.arrow
        // The number of the footnote whose reference the pointer is on.
        var note = 0
        // The pointer is on a link.
        var onLink = false
        // The pointer is on the drawing of a diagram.
        var onFigure = false
        // The pointer is at the edge of a column of a table.
        var onColumnEdge = false
        var columnEdge = mdcore_table_edge()
        // A control of a table is over its table, and over the edge of a
        // column there: the page under it has no pointer shape and no
        // line of an edge. The controls are placed first, so a control
        // that shows now counts.
        hoverTable(at: hasDocument && shown.contains(point) ? point : nil)
        let onTableControl = tableHandles?.covers(convert(point, from: page)) == true
        if hasDocument, shown.contains(point), !onTableControl {
            switch mdcore_pointer_shape(ctx, point.x, point.y, &note, &columnEdge) {
            case MDCORE_POINTER_TEXT: cursor = .iBeam
            case MDCORE_POINTER_NOTE: cursor = .pointingHand
            case MDCORE_POINTER_LINK:
                onLink = true
                // In Edit mode a click on a link puts the caret in its
                // text; with Command it opens the link.
                cursor = !isEditable || NSEvent.modifierFlags.contains(.command) ? .pointingHand : .iBeam
            case MDCORE_POINTER_PICTURE:
                // A picture in a link. In Read mode, and in Edit mode with
                // Command, a click follows the link; in Edit mode a click
                // opens what changes the picture: the arrow.
                if !isEditable || NSEvent.modifierFlags.contains(.command) {
                    onLink = true
                    cursor = .pointingHand
                }
            case MDCORE_POINTER_FIGURE:
                onFigure = true
                // A drag moves the drawing, as in the web page (Read mode:
                // in Edit mode a click puts the caret there).
                if !isEditable { cursor = figureDrag != nil ? .closedHand : .openHand }
            case MDCORE_POINTER_COLUMN:
                // Not while the page or a table scrolls: the edges go past
                // the pointer then, and each would show its line for a
                // moment. The end of the scroll looks again.
                if scrollEnd == nil {
                    cursor = .columnResize
                    onColumnEdge = true
                }
            case MDCORE_POINTER_BUSY:
                // A frame has the core. The main thread
                // does not wait for it: the cursor stays, and one later
                // call asks again.
                return retryPointerShapeSoon()
            default: break
            }
        }
        // In Edit mode a click on a value of front matter opens its field.
        if isEditable, hasDocument, shown.contains(point), mdcore_front_value_at(ctx, point.x, point.y) >= 0 {
            cursor = .iBeam
        }
        // While a drag moves the edge of a column, also where the edge
        // does not follow the pointer (a column at its least width).
        if columnDrag != nil { cursor = .columnResize }
        // The edge at the pointer shows as a line down its table, and the
        // one of a drag stays until the button goes up.
        if columnDrag == nil { showColumnEdge(onColumnEdge ? columnEdge : nil) }
        if scrollView.documentCursor !== cursor { scrollView.documentCursor = cursor }
        hoverNote(note, at: point)
        hoverLink(onLink)
        hoverFigure(onFigure ? point : nil)
        hoverCodeBlock(at: hasDocument && shown.contains(point) ? point : nil)
        hoverFrontItem(at: hasDocument && shown.contains(point) ? point : nil)
    }

    // MARK: - The controls of a table

    /// Made for the first table that the pointer is on.
    private var tableHandles: TableHandles?

    /// Where the controls of a table can show: not over the toolbar, and
    /// not over a scroll bar that takes room.
    var tableControlsArea: NSRect {
        NSRect(x: bounds.minX, y: topInset, width: pageWidth, height: bounds.maxY - topInset)
    }

    /// The frame of the table of a cell in this view, at the scroll
    /// offset of now.
    func tableFrame(of cell: mdcore_table_cell) -> NSRect {
        convert(NSRect(x: cell.frame_x, y: cell.frame_y, width: cell.frame_width, height: cell.frame_height), from: page)
    }

    /// The place of the pointer in this view from the system: the
    /// window's own value is late while a menu has the events.
    func pointerNow() -> NSPoint {
        window.map { convert($0.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil) } ?? .zero
    }

    /// Selects the column (`true`) or the row of a cell of a table, for
    /// the control that opens its menu.
    func selectTable(_ cell: mdcore_table_cell, column: Bool) {
        // The keys go to the page, as after a click in it: a copy or a
        // delete is of the cells, not of the text of a Find field.
        window?.makeFirstResponder(self)
        guard mdcore_table_select(ctx, cell.id, column ? -1 : cell.row, column ? cell.column : -1) else { return }
        // As Select All: the place of the page stays.
        updatePageArea()
        noteFormatting()
        setNeedsDraw()
    }

    /// The cell of a table at a point of this view with its places, for
    /// the controls: with no wait for the core. `probe` moves the point
    /// that the core looks at, for a pointer on a control.
    func tableTarget(at pointer: NSPoint, probe: NSSize = .zero) -> TableHandles.Pointer {
        let point = page.convert(NSPoint(x: pointer.x + probe.width, y: pointer.y + probe.height), from: self)
        var cell = mdcore_table_cell()
        let found = mdcore_table_cell_near(ctx, point.x, point.y, TableHandles.rowBand, &cell)
        guard found > 0 else { return found < 0 ? .busy : .none }
        let all = tableFrame(of: cell)
        // The page is not turned or scaled in this view: the places of
        // the column and the row move as the frame of the table does.
        let dx = all.minX - cell.frame_x, dy = all.minY - cell.frame_y
        return .cell(.init(
            cell: cell,
            columnFrame: NSRect(x: cell.x + dx, y: all.minY, width: cell.width, height: all.height),
            rowFrame: cell.row < 0 ? nil : NSRect(x: all.minX, y: cell.y + dy, width: all.width, height: cell.height),
            tableFrame: all, pointer: pointer))
    }

    /// The table that shows its controls for a pointer at a point of this
    /// view: the one that the pointer is on, or one a little under it.
    private func hoverTarget(at pointer: NSPoint) -> TableHandles.Pointer {
        var found = tableTarget(at: pointer, probe: tableHandles?.probe(at: pointer) ?? .zero)
        // A pointer a little above a table, on no table, shows the pill of
        // that table: it is there when the pointer comes down to it. The
        // look goes down in steps, the nearest first: one look at the full
        // height goes past the bottom of a low table from near its top. A
        // step is less than the height of a table of one row at the
        // smallest text size, so no table is between two looks.
        // Of the edge controls, only one that such a pointer is on shows
        // (`TableHandles.show`).
        for reach in stride(from: TableHandles.approachStep, through: TableHandles.approach, by: TableHandles.approachStep) {
            guard case .none = found, canExpandTables else { break }
            found = tableTarget(at: pointer, probe: NSSize(width: 0, height: reach))
        }
        return found
    }

    /// The pointer is at `point` of the page, or not on the page (`nil`):
    /// the controls of the table there show (the pill with Copy and
    /// Expand Table, and in Edit Mode the controls on its edges).
    fileprivate func hoverTable(at point: NSPoint?) {
        guard let point else {
            tableHandles?.show(nil)
            return
        }
        let pointer = convert(point, from: page)
        // While a button is down the controls go, but not the one that the
        // press is on: its target stays until the button goes up.
        if NSEvent.pressedMouseButtons != 0 {
            if tableHandles?.covers(pointer) != true { tableHandles?.show(nil) }
            return
        }
        if tableHandles?.follows(pointer) == true { return }
        switch hoverTarget(at: pointer) {
        case .busy: retryPointerShapeSoon()
        case .none: tableHandles?.show(nil)
        case .cell(let target):
            if tableHandles == nil { tableHandles = TableHandles(host: self, above: scrollView) }
            tableHandles?.show(target)
        }
    }

    #if DEBUG
    /// Debug builds launched with `-MarkdownPreview.debugTableControls
    /// "x,y"` show the controls of a table for a pointer at that point of
    /// the view, and with a third number first scroll the page to that
    /// offset: for a check in a window that is not in front, where the
    /// app looks at no pointer.
    fileprivate func debugTableControls() {
        guard let value = UserDefaults.standard.string(forKey: "MarkdownPreview.debugTableControls") else { return }
        let numbers = value.split(separator: ",").compactMap { Double($0) }
        guard numbers.count >= 2 else { return }
        if numbers.count > 2 { scroll(toY: numbers[2]) }
        // After the scroll: its frame has the core for a short time.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, case .cell(let target) = self.hoverTarget(at: NSPoint(x: numbers[0], y: numbers[1])) else { return }
            if self.tableHandles == nil { self.tableHandles = TableHandles(host: self, above: self.scrollView) }
            self.tableHandles?.show(target)
        }
    }
    #endif

    /// The core worked on a frame: what the pointer shows stays, and one
    /// call a little later asks again.
    private func retryPointerShapeSoon() {
        guard !pointerShapeRetryScheduled else { return }
        pointerShapeRetryScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            self?.pointerShapeRetryScheduled = false
            self?.updatePointerShape()
        }
    }

    // MARK: - The buttons of a code block

    /// The pointer is at `point` of the page, or not on the page (`nil`).
    private func hoverCodeBlock(at point: NSPoint?) {
        var block = mdcore_code_block()
        let found = point.map { mdcore_code_block_at(ctx, $0.x, $0.y, &block) } ?? 0
        if found < 0 { return retryPointerShapeSoon() }
        guard found > 0, NSEvent.pressedMouseButtons == 0 else { return leavePills(diagram: false) }
        showCodePills(block)
    }

    /// The pills of a code block: its buttons, and for code in a fence
    /// the name of its language, which a press changes.
    private func showCodePills(_ block: mdcore_code_block) {
        // The word of the fence comes with the card (`mdcore_code_block_at`):
        // a move of the pointer waits for nothing of the core.
        let language = block.fenced ? Self.shownLanguage(withUnsafeBytes(of: block.language) {
            String(decoding: $0.prefix(block.language_length), as: UTF8.self)
        }) : nil
        showPills(on: PillTarget(isDiagram: false, id: block.id,
                                 frame: NSRect(x: block.x, y: block.y, width: block.width, height: block.height),
                                 wrapped: block.wrapped, language: language, revision: layoutRevision))
    }

    // MARK: - The language of a code block

    /// The language of a code block as its source has it; nil for a block
    /// with no fence.
    private func codeLanguage(_ id: Int) -> String? {
        var length = 0
        guard let bytes = mdcore_code_language(ctx, id, &length) else { return nil }
        return String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self)
    }

    /// The languages of the list: those of the app's catalog, with the
    /// ones that only the native page colors, as the core offers them.
    private static let codeLanguages: [CodeLanguageOption] = {
        var offered: Set<String> = []
        var length = 0
        while let bytes = mdcore_code_language_name(offered.count, &length) {
            offered.insert(String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self))
        }
        return CodeLanguageCatalog.list(with: offered)
    }()

    /// The name that the pill shows for the word of a fence: the name of
    /// its language ("JavaScript" for "js", "Plain Text" for a fence
    /// with no word), or the word itself when no language of the list
    /// has it.
    private static func shownLanguage(_ word: String) -> String {
        CodeLanguageCatalog.name(of: word, in: codeLanguages) ?? word
    }

    /// The popover with the list of the languages, while it shows.
    private var languagePopover: NSPopover?

    /// Shows the list of the languages on the name in the pill of a
    /// block (the list of the formatting bar): the reader takes one, or
    /// types a name. In Read mode too, as a click on a task is a change
    /// of the document there.
    private func showLanguagePopover(for id: Int) {
        discardLanguagePopover()
        guard let language = codeLanguage(id), let hud = blockHUD else { return }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        let list = NSHostingController(rootView: CodeLanguagePopover(
            languages: Self.codeLanguages, offersOther: true, current: language
        ) { [weak self, weak popover] name in
            popover?.close()
            CodeLanguageCatalog.remember(name, in: Self.codeLanguages)
            self?.setCodeLanguage(id, to: name)
        })
        popover.contentViewController = list
        // The size of the list before the popover shows: a popover that
        // gets its size after that grows up from its lower edge, over the
        // pill, and its arrow is then above the name.
        popover.contentSize = list.view.fittingSize
        languagePopover = popover
        // The pill stays while its popover shows, also with the pointer
        // on the popover and not on the block.
        hud.present(popover)
    }

    /// The popover of a language goes, with no change.
    private func discardLanguagePopover() {
        languagePopover?.close()
    }

    /// Gives a code block another language: one change of the document.
    /// In Edit mode it is one step of Undo, and the owner saves it with
    /// the other edits; in Read mode the owner saves it at once, as it
    /// does a click on a task.
    private func setCodeLanguage(_ id: Int, to name: String) {
        guard let current = codeLanguage(id), name != current else { return }
        // The language that the block has already, by another of its
        // names ("js" for JavaScript, no word for Plain Text): the row
        // with the check mark changes nothing in the document.
        if let chosen = CodeLanguageCatalog.option(of: name, in: Self.codeLanguages),
           chosen == CodeLanguageCatalog.option(of: current, in: Self.codeLanguages) { return }
        // All of the document, before the change: its text is what is
        // saved.
        finishLoading()
        guard mdcore_code_set_language(ctx, id, name, name.utf8.count) else {
            // A name that the line of a fence cannot have (white space
            // in it, or the character of its fence).
            NSSound.beep()
            return
        }
        if isEditable {
            // The caret can be far from the card, and the view stays at
            // the card.
            discardImagePopover()
            didEditAwayFromCaret()
            return
        }
        changedInReadMode()
    }

    /// A control of the page changed the text in Read mode: the owner
    /// saves it at once, as it does a click on a task.
    private func changedInReadMode() {
        let markdown = sourceText()
        // `open` compares with the text that the view shows: the owner
        // gives this text back after it saved it, and nothing is to do.
        shownMarkdown = markdown
        hidePills()
        setNeedsDraw()
        updatePageArea()
        // The saved text comes back as the text that shows, which tells
        // Find nothing: the count of the matches is told here.
        noteFindCount()
        documentChangedInReadMode?(markdown)
    }

    /// What a print of the page needs: the text of the document as the
    /// reader has it now (with the changes that are not saved), the store
    /// of its pictures, which has the ones that the page loaded, and
    /// whether this page shows its front matter closed: another window
    /// can have changed the setting since this one read it.
    typealias PaperSource = (markdown: String, images: NativeImageStore, frontClosed: Bool)
    func paperSource() -> PaperSource {
        // A value of front matter that the reader typed and did not end
        // with Return is in the text that prints, and so is the key of a
        // new entry, as in the text that is saved.
        commitFrontValue()
        return (sourceTextWithFrontKey(counts: false), imageStore, frontClosed)
    }

    /// All of the text of the document, as the core has it now. Never
    /// the first part of a document that is still loading: that would be
    /// saved as the document.
    private func sourceText() -> String {
        finishLoading()
        var length = 0
        let bytes = mdcore_source(ctx, &length)
        // A document with no text has no bytes, and that is its text.
        return String(decoding: UnsafeRawBufferPointer(start: bytes, count: bytes == nil ? 0 : length), as: UTF8.self)
    }

    // MARK: - The pills of a block

    private var blockGlassHUD: BlockGlassHUD {
        if let hud = blockHUD { return hud }
        let hud = BlockGlassHUD()
        // The wheel over the pills scrolls the page under them: they go
        // with their block, and another place is under the pointer.
        hud.scrollTarget = scrollView
        // A pinch over the pills is one over the page or its diagram.
        hud.magnifyTarget = page
        hud.didScroll = { [weak self] _ in
            self?.followPills()
            self?.updatePointerShape()
        }
        hud.perform = { [weak self] block, act in
            switch (block.kind, act) {
            case (.diagram, _): self?.figureAction(act, block: block.id)
            case (.code, "copy"): self?.copyCodeBlock(block.id)
            case (.code, "wrap"): self?.wrapCodeBlock(block.id, !block.wrapped)
            case (.code, "language"): self?.showLanguagePopover(for: block.id)
            default: break
            }
        }
        addSubview(hud, positioned: .above, relativeTo: scrollView)
        blockHUD = hud
        return hud
    }

    /// The pills on a block, or moved there. Nothing for the block where
    /// they show already: a scroll placed them (`followPills`) before the
    /// look at the pointer.
    private func showPills(on target: PillTarget) {
        let hud = blockHUD
        // The pills stay on the block of their popover while it shows.
        if hud?.isPinned == true { return }
        if target == pillTarget, hud?.shownBlock != nil { return }
        pillTarget = target
        placePills()
    }

    /// The pills at the place of their block in the view now.
    private func placePills() {
        guard let target = pillTarget else { return }
        let hud = blockGlassHUD
        hud.show(.init(kind: target.isDiagram ? .diagram : .code, id: target.id, frame: convert(target.frame, from: page),
                       level: target.level, hasPopup: target.isDiagram && appParts != nil, wrapped: target.wrapped,
                       language: changesDocument ? target.language : nil),
                 scale: textZoom, visibleTop: topInset)
        if hud.shownBlock == nil { pillTarget = nil }
    }

    /// The pointer left a block of `kind`: its pills go, but not while the
    /// pointer is on them (`BlockGlassHUD.leave`).
    private func leavePills(diagram: Bool) {
        guard let hud = blockHUD else { return }
        hud.leave(diagram ? .diagram : .code)
        if hud.shownBlock == nil { pillTarget = nil }
    }

    /// Opens a table alone in a window, at all of its width (Expand).
    /// `cell` is a cell of it, with the frame of the table in the page:
    /// the title of the window is the heading above it, and the window
    /// grows from it.
    func expandTable(at cell: mdcore_table_cell) {
        guard let markdown = tableMarkdown(cell.id) else { return }
        let title = sectionTitle(atTop: cell.frame_y)
        let frame = NSRect(x: cell.frame_x, y: cell.frame_y, width: cell.frame_width, height: cell.frame_height)
        appParts?.presentTable(markdown: markdown, title: title, of: self, sourceFrame: screenFrameSource(of: frame))
    }

    /// Puts the source of a table on the pasteboard, as Copy of the
    /// window of a table does. False for a table that is not there now.
    func copyTable(_ id: Int) -> Bool {
        guard let markdown = tableMarkdown(id) else { return false }
        return putOnPasteboard(markdown)
    }

    /// A table alone as a Markdown table, with the source of each cell
    /// (a table of HTML: its HTML).
    private func tableMarkdown(_ id: Int) -> String? {
        // Of the whole document: a large one can still be loading.
        finishLoading()
        var length = 0
        guard let bytes = mdcore_table_markdown(ctx, id, &length), length > 0 else { return nil }
        return String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self)
    }

    /// Gives where a rectangle of the page is on the screen, for a window
    /// of one block that grows from the block and goes back to it: the
    /// part of it that shows below the toolbar, at the scroll position of
    /// the time of the call. `nil` when none of it shows (the page is on
    /// another Space, in a tab that does not show, or scrolled away), and
    /// when the page shows another file by then. The rectangle is of the
    /// layout of now, as the one of a picture for the system's panel: after
    /// a new layout of the same file, it is where the block was.
    private func screenFrameSource(of pageRect: NSRect) -> () -> NSRect? {
        let document = documentURL
        return { [weak self] in
            guard let self, self.documentURL == document, let window = self.window, window.isVisible,
                  window.isOnActiveSpace, !self.isHiddenOrHasHiddenAncestor else { return nil }
            let shown = NSRect(x: 0, y: self.topInset, width: self.bounds.width,
                               height: self.bounds.height - self.topInset - self.bottomInset)
            let part = self.convert(pageRect, from: self.page).intersection(shown)
            guard part.width >= 1, part.height >= 1 else { return nil }
            return window.convertToScreen(self.convert(part, to: nil))
        }
    }

    /// The title of the section that a height of the page is in: the
    /// heading above it, for the title of a window of one block.
    private func sectionTitle(atTop top: CGFloat) -> String? {
        var heading = mdcore_heading_at(ctx, top)
        // -2: a frame has the core for a short time, so it asks again.
        for _ in 0..<50 where heading == -2 {
            usleep(1000)
            heading = mdcore_heading_at(ctx, top)
        }
        guard heading >= 0 else { return nil }
        let headings = outlineHeadings()
        return headings.indices.contains(heading) ? headings[heading].title : nil
    }

    /// The pills go now, also while the pointer is on them.
    private func hidePills() {
        blockHUD?.hide()
        pillTarget = nil
    }

    /// The pills follow their block at each scroll of the page, by the
    /// wheel or not (keys, the scroll bar, a jump), and after a new
    /// layout. A scroll only moves the page: the frame of the block in
    /// the page is the same, and only the conversion to the view is new.
    /// A new layout (a size, a zoom, a theme) gives the block another
    /// frame: a diagram's comes from the core, and a code block's from
    /// the look at the pointer that follows (`updatePointerShape`). The
    /// pointer that stays on the pills keeps them, so without this they
    /// stayed over other text and acted on a block that had scrolled away.
    private func followPills() {
        guard let target = pillTarget, blockHUD?.shownBlock != nil else { return }
        if target.revision == layoutRevision {
            placePills()
        } else if target.isDiagram {
            refreshFigurePills(target.id)
        } else {
            // A code block's frame comes from the look at the pointer, and
            // a new layout can move the block: the pills go, and come back
            // in the right place when the pointer moves over the block.
            hidePills()
        }
    }

    /// Puts the code of a block on the pasteboard: its lines, with no
    /// fence lines, as the web page's Copy does.
    private func copyCodeBlock(_ id: Int) {
        // All of the code, also in a large document that is still loading.
        finishLoading()
        var length = 0
        guard let bytes = mdcore_code_text(ctx, id, &length) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self),
                                       forType: .string)
    }

    /// True for a point of the page on the title of an alert that folds
    /// (in Read mode only).
    fileprivate func isFoldTitle(at point: NSPoint) -> Bool {
        hasDocument && mdcore_fold_at(ctx, point.x, point.y)
    }

    /// Opens or closes the alert that folds whose title is at a point of
    /// the page, as a click on that title does in Read mode. The core
    /// refuses in Edit mode, where each alert shows open. The alert gets
    /// another height.
    fileprivate func toggleFold(at point: NSPoint) {
        let slide = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard hasDocument, mdcore_fold_toggle(ctx, point.x, point.y, slide) else { return }
        foldChanged()
    }

    /// Opens or closes an alert by its title block, for an accessibility
    /// client: at once, so the client finds its blocks or not right
    /// after. False for a block that is no title of an alert that folds.
    func toggleFoldForAccessibility(_ title: Int) -> Bool {
        guard hasDocument, mdcore_fold_toggle_block(ctx, title, false) else { return false }
        foldChanged()
        return true
    }

    private func foldChanged() {
        // A key scroll in progress would go on from the old page.
        endScrollAnimation()
        setNeedsDraw()
        updatePageArea()
        updatePointerShape()
    }

    // MARK: - The columns of a table

    /// The edge of a column of a table at `point` of the page: in a row
    /// of the table, at the right edge of a column. A drag of it gives the column
    /// another width, in Read mode and in Edit Mode.
    fileprivate func columnEdge(at point: NSPoint) -> mdcore_table_edge? {
        var edge = mdcore_table_edge()
        return hasDocument && mdcore_table_edge_at(ctx, point.x, point.y, &edge) ? edge : nil
    }

    /// Shows the edge of a column as a line down its table, or none. The
    /// core is asked only for another edge: this runs for each move of
    /// the pointer.
    fileprivate func showColumnEdge(_ edge: mdcore_table_edge?) {
        let shown = edge.map { ColumnEdge(id: $0.id, column: $0.column) }
        guard shown != shownColumnEdge else { return }
        shownColumnEdge = shown
        if mdcore_table_edge_show(ctx, shown?.id ?? 0, shown?.column ?? -1) { setNeedsDraw() }
    }

    /// How near, in points, a drag of a column edge must come to the width
    /// that the column had at the press to stop at that width.
    private static let columnStartSnap: CGFloat = 4

    /// Moves the edge of the column of `columnDrag` to the pointer at `x`
    /// in the window. Near the width of the press the edge stops at that
    /// width, and when the drag comes back to it, the trackpad taps once,
    /// as a guide of the system does: the reader can find the old width
    /// again without seeing it. A column that the room of its table
    /// squeezed below the least width does not get its width again, so
    /// it has no stop and no tap.
    fileprivate func dragColumn(to x: CGFloat) {
        guard let drag = columnDrag else { return }
        let offset = x - drag.downX
        let canReturn = drag.edge.width >= drag.edge.least - 0.01 && drag.edge.width <= drag.edge.most + 0.01
        let atStart = canReturn && abs(offset) <= Self.columnStartSnap
        columnDrag?.atStart = atStart
        if atStart, !drag.atStart {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        setColumn(drag.edge, width: drag.edge.width + (atStart ? 0 : offset))
    }

    /// Gives the column of an edge another width, or with no width the
    /// width of its name. The table gets another height.
    fileprivate func setColumn(_ edge: mdcore_table_edge, width: CGFloat?) {
        // No width: 0, which is the width of the name for the core.
        guard mdcore_table_set_column(ctx, edge.id, edge.column, width.map { max($0, 1) } ?? 0) else { return }
        // A key scroll in progress would go on from the old page.
        endScrollAnimation()
        setNeedsDraw()
        updatePageArea()
        updateCaretIndicator()
    }

    /// Wraps the lines of a block, or makes them one line each again. The
    /// block gets another height.
    private func wrapCodeBlock(_ id: Int, _ wrapped: Bool) {
        finishLoading()
        guard mdcore_code_set_wrapped(ctx, id, wrapped) else { return }
        setNeedsDraw()
        updatePageArea()
        updateCaretIndicator()
        // The pill shows the other button now, and stays on the block.
        updatePointerShape()
    }

    // MARK: - The scroll views of code blocks

    /// The system's own scroll view on each code block that scrolls
    /// sideways, and on each table that is wider than the text (over all
    /// of the width of the page, to a little below the table), near the
    /// visible part of the page: over the card, for
    /// its scroller and its scrolling (the wheel, the trackpad with its
    /// momentum and its bounce). The core draws the text and moves it to
    /// where the scroll view is. By the number of the block.
    /// In a window of one table (`fillsWidth`) the scroll view goes down
    /// to the end of the page, which is the bottom of the window or lower:
    /// the scroller is at the edge of the window, not under the table.
    private var codeScrollers: [Int: CodeScrollView] = [:]
    private var spareCodeScrollers: [CodeScrollView] = []
    private var codeScrollerBuffer = [mdcore_scrolling_code](repeating: mdcore_scrolling_code(), count: 16)
    /// The range of the page that the scroll views are for, its layout,
    /// and the end of the page that they go down to (0 when they do not).
    private var codeScrollerRange: (top: CGFloat, bottom: CGFloat, revision: Int, pageEnd: CGFloat)?

    /// As `updateTaskCheckBoxes`, for the scroll views of code blocks.
    private func updateCodeScrollers() {
        let viewHeight = scrollView.contentView.bounds.height
        let pageEnd = fillsWidth ? page.frame.maxY : 0
        if let range = codeScrollerRange,
           scrollY - viewHeight / 4 >= range.top, scrollY + viewHeight * 1.25 <= range.bottom,
           range.revision == layoutRevision, range.pageEnd == pageEnd { return }
        var count = 0
        if hasDocument {
            // A view of room above and below, but not while the window
            // changes its size: each step of that moves each view.
            let room = inLiveResize ? 0 : viewHeight
            let top = scrollY - room, bottom = scrollY + viewHeight + room
            count = mdcore_scrolling_codes(ctx, top, bottom, &codeScrollerBuffer, codeScrollerBuffer.count)
            if count > codeScrollerBuffer.count {
                codeScrollerBuffer = Array(repeating: mdcore_scrolling_code(), count: count)
                count = min(mdcore_scrolling_codes(ctx, top, bottom, &codeScrollerBuffer, count), count)
            }
            codeScrollerRange = (top, bottom, layoutRevision, pageEnd)
        }
        // No animation of a move: the view goes with the text, which has
        // none.
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        NSAnimationContext.current.allowsImplicitAnimation = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer {
            CATransaction.commit()
            NSAnimationContext.endGrouping()
        }
        var shown: [Int: CodeScrollView] = [:]
        for block in codeScrollerBuffer.prefix(count) {
            let scroller = codeScrollers.removeValue(forKey: block.id) ?? spareCodeScrollers.popLast() ?? {
                let made = CodeScrollView()
                made.scrolled = { [weak self] scroller, x in self?.codeBlockScrolled(scroller, to: x) }
                page.addSubview(made)
                return made
            }()
            scroller.id = block.id
            var card = NSRect(x: block.x, y: block.y, width: block.width, height: block.height)
            if fillsWidth { card.size.height = max(card.height, pageEnd - card.minY) }
            scroller.show(card: card, scrollX: block.scroll_x, mostX: block.most_x)
            shown[block.id] = scroller
        }
        for scroller in codeScrollers.values {
            scroller.isHidden = true
            spareCodeScrollers.append(scroller)
        }
        codeScrollers = shown
    }

    /// Who takes a scroll over a code block that scrolls sideways: its
    /// scroll view for a sideways one, the page's for one that goes up
    /// and down (a scroll view keeps a scroll in the way that it cannot
    /// go, so the page would not move with the pointer on a block). The
    /// window's local monitor only looks at each scroll and says its way;
    /// the window then gives the scroll to the view that its hit test
    /// names (`CodeScrollView.hitTest`), as for each scroll. So a block's
    /// scroll view gets the scroll the usual way, and AppKit moves it
    /// with each refresh of the display (responsive scrolling).
    private var scrollMonitor: Any?

    /// From the window's local monitor, for each scroll event before the
    /// window gives it to a view: the event that goes on, or nil for one
    /// that zoomed a diagram.
    private func noteScroll(_ event: NSEvent) -> NSEvent? {
        guard event.window === window else { return event }
        if zoomFigureByWheel(event) { return nil }
        // A trackpad gesture or its momentum has phases; each step of a
        // mouse wheel is one scroll of its own. The way of a gesture is
        // the one of its first event, which the window gives the gesture
        // to; its momentum goes the same way.
        let gesture = event.phase != [] || event.momentumPhase != []
        guard !gesture || event.phase.contains(.began) else { return event }
        let point = page.convert(event.locationInWindow, from: nil)
        let sideways = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
        for scroller in codeScrollers.values {
            scroller.takesScroll = sideways && !scroller.isHidden && scroller.frame.contains(point)
        }
        return event
    }

    /// Not nil while the page or a table scrolls: each move comes less
    /// than `scrollPause` after the one before, and the timer fires after
    /// the last one.
    private var scrollEnd: Timer?
    private static let scrollPause: TimeInterval = 0.15

    private func noteScrolling() {
        if let scrollEnd {
            scrollEnd.fireDate = Date(timeIntervalSinceNow: Self.scrollPause)
            return
        }
        let timer = Timer(timeInterval: Self.scrollPause, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.scrollingEnded() }
        }
        RunLoop.main.add(timer, forMode: .common)
        scrollEnd = timer
    }

    /// The scroll stopped: what is under the pointer shows again.
    private func scrollingEnded() {
        scrollEnd = nil
        updatePointerShape()
    }

    /// The scroll view of a block moved: the text goes with it.
    private func codeBlockScrolled(_ scroller: CodeScrollView, to x: CGFloat) {
        guard mdcore_code_scroll_to(ctx, scroller.id, x) else { return }
        // AppKit moves the scroll view with the steps of a gesture and its
        // momentum, not each through the window's monitor: each move says
        // that the scroll goes on.
        noteScrolling()
        // The columns of a table that scrolls moved under the controls:
        // they go, and the look at the pointer shows them again.
        tableHandles?.hide()
        updatePointerShape()
        setNeedsDraw()
        updateCaretIndicator()
    }

    // MARK: - The text of a footnote beside its number

    /// The bubble with the text of a footnote, while the pointer is on
    /// the number of that footnote in the text.
    private var noteBubble: NSPopover?
    /// The number of the footnote that the bubble is for, or waits for.
    private var noteBubbleNumber = 0
    private var noteBubbleWork: DispatchWorkItem?

    /// The pointer is at `point`, on the number of footnote `number` in
    /// the text (0 for a point on none). A pointer that stays on the
    /// number of a footnote for a moment shows the text of that footnote:
    /// a reader reads it with no jump, and in Edit mode with no move of
    /// the caret.
    private func hoverNote(_ number: Int, at point: NSPoint) {
        // Not while a button is down: the reader selects text or clicks.
        guard number > 0, NSEvent.pressedMouseButtons == 0 else {
            hideNoteBubble()
            return
        }
        guard number != noteBubbleNumber else { return }
        hideNoteBubble()
        noteBubbleNumber = number
        let work = DispatchWorkItem { [weak self] in self?.showNoteBubble(number, at: point) }
        noteBubbleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private func showNoteBubble(_ number: Int, at point: NSPoint) {
        var length = 0
        guard number == noteBubbleNumber, window != nil,
              let bytes = mdcore_note_text(ctx, number, &length), length > 0 else { return }
        let text = String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self)
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: NSFont.systemFontSize)
        label.isSelectable = false
        // The size of the text in lines of not more than the widest
        // bubble: the bubble gets it as a frame, because a popover gives
        // a view with only constraints no width.
        let widest: CGFloat = 340
        let padding = NSSize(width: 12, height: 10)
        let fitted = label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: widest, height: .greatestFiniteMagnitude))
            ?? NSSize(width: widest, height: 20)
        let textSize = NSSize(width: min(ceil(fitted.width), widest), height: ceil(fitted.height))
        label.frame = NSRect(origin: NSPoint(x: padding.width, y: padding.height), size: textSize)
        let size = NSSize(width: textSize.width + 2 * padding.width, height: textSize.height + 2 * padding.height)
        let content = NSViewController()
        content.view = NSView(frame: NSRect(origin: .zero, size: size))
        content.view.addSubview(label)
        let bubble = NSPopover()
        bubble.contentViewController = content
        bubble.contentSize = size
        // The app closes it: it must not take the keys from the page.
        bubble.behavior = .applicationDefined
        bubble.animates = false
        bubble.show(relativeTo: NSRect(x: point.x - 4, y: point.y - 12, width: 8, height: 24), of: page, preferredEdge: .maxY)
        noteBubble = bubble
    }

    /// The pointer went out of the page: the cursor of the page does not
    /// go with it. The system sets the arrow when the pointer leaves the
    /// scroll view, but not when the cursor of the document changed a
    /// moment before (text, then the space between two lines): then the
    /// text cursor stayed in the toolbar. Only for the cursor that the
    /// page showed: the one of the view that the pointer went into stays.
    fileprivate func dropPageCursor() {
        guard NSCursor.current === scrollView.documentCursor else { return }
        NSCursor.arrow.set()
    }

    fileprivate func pointerLeftPage() {
        hideNoteBubble()
        hoverLink(false)
        // The pill stays while the pointer is on it (`BlockGlassHUD.leave`).
        hoverCodeBlock(at: nil)
        hoverFrontItem(at: nil)
        // The line of an edge goes with the pointer, but not the one of a
        // drag, which can go out of the page.
        if columnDrag == nil { showColumnEdge(nil) }
    }

    // MARK: - The address of a link under the pointer

    /// The text for the reader of where a link goes, from its target as
    /// the document has it; `nil` for a target that is no address.
    var linkDestination: ((String) -> String?)?

    private var linkAddress: LinkAddressView?
    private var linkAddressWork: DispatchWorkItem?

    /// The pointer is on a link, or on none. The address of the link shows
    /// in a corner of the view, as a browser shows it. The target comes
    /// from the core in a call that can wait for a frame, so it is asked
    /// for a little later and not at each move of the pointer: one call
    /// for each tenth of a second that the pointer is on links.
    private func hoverLink(_ onLink: Bool) {
        guard onLink, NSEvent.pressedMouseButtons == 0 else {
            linkAddressWork?.cancel()
            linkAddressWork = nil
            linkAddress?.isHidden = true
            return
        }
        guard linkAddressWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.showLinkAddress() }
        linkAddressWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    private func showLinkAddress() {
        linkAddressWork = nil
        // Not while a button is down, also one that went down after the
        // pointer came to the link.
        guard let window, window.isKeyWindow, NSEvent.pressedMouseButtons == 0 else {
            linkAddress?.isHidden = true
            return
        }
        let point = page.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard let target = link(at: point), let text = linkDestination?(target) ?? Optional(target), !text.isEmpty else {
            linkAddress?.isHidden = true
            return
        }
        let address = linkAddress ?? {
            let made = LinkAddressView()
            addSubview(made, positioned: .above, relativeTo: scrollView)
            linkAddress = made
            return made
        }()
        address.show(text, in: bounds)
    }

    private func hideNoteBubble() {
        noteBubbleWork?.cancel()
        noteBubbleWork = nil
        noteBubbleNumber = 0
        noteBubble?.close()
        noteBubble = nil
    }

    private var pointerShapeRetryScheduled = false

    @objc private func windowDidBecomeKey() {
        updatePointerShape()
        updateCaretIndicator()
    }

    @objc private func windowDidResignKey() {
        // The pointer is not this window's now: no event says when it
        // leaves a link, or a table.
        hoverLink(false)
        hoverTable(at: nil)
        updateCaretIndicator()
    }

    /// Called with the target of a link that the reader clicked, as the
    /// document has it (not resolved against the folder of the document),
    /// and true for a click that asks for a new tab (Command in Read mode,
    /// or the middle button).
    var linkActivated: ((String, Bool) -> Void)?
    /// The menu for a link, from its target; `nil` for none.
    var linkMenu: ((String) -> NSMenu?)?

    /// The target of the link that a point of the page is on.
    fileprivate func link(at point: NSPoint) -> String? {
        var length = 0
        guard hasDocument, let target = mdcore_link_at(ctx, point.x, point.y, &length) else { return nil }
        return String(decoding: UnsafeRawBufferPointer(start: target, count: length), as: UTF8.self)
    }

    /// Goes to the place that a fragment of an address names: a tag of raw
    /// HTML with that `id` or `name`, else a heading, by its text as an
    /// address has it, or the top of the page. False for a fragment of no
    /// place.
    @discardableResult
    func scroll(toFragment fragment: String) -> Bool {
        // The place can be in the part of a large document that is
        // not read yet.
        finishLoading()
        if scroll(toAnchor: fragment) { return true }
        switch MarkdownLinkTarget.place(forFragment: fragment, titles: outlineHeadings().map(\.title)) {
        case .heading(let heading):
            return scroll(toHeading: heading)
        case .top:
            scrollToTop()
            return true
        case nil:
            return false
        }
    }

    private func scroll(toAnchor name: String) -> Bool {
        var target = 0.0
        let bytes = Array(name.utf8)
        guard hasDocument, mdcore_anchor_top(ctx, bytes, bytes.count, &target) else { return false }
        scroll(toPlace: target)
        return true
    }

    /// Scrolls to a heading, counted from 0 in the order of the outline.
    /// False for no such heading.
    @discardableResult
    func scroll(toHeading index: Int) -> Bool {
        var target = 0.0
        guard hasDocument, mdcore_heading_top(ctx, index, &target) else { return false }
        scroll(toPlace: target)
        return true
    }

    private func scroll(toPlace target: Double) {
        endScrollAnimation()
        // The page can have another height with that part laid out.
        updatePageArea()
        scroll(toY: target - topInset - Self.headingRoom)
        setNeedsDraw()
    }

    /// Room above a heading that the view goes to: the room of the web
    /// page, and less than `activeHeadingLine`, so the heading is then the
    /// one that the reader is in.
    private static let headingRoom: CGFloat = 12

    /// Called at each step of a scroll.
    var scrollDidChange: (() -> Void)?

    /// The offset of the page at the top of the view, and the height of
    /// the part of the view that shows the page.
    var scrollMetrics: (position: CGFloat, viewportHeight: CGFloat) { (scrollY, visibleHeight) }

    /// The heading that the reader is in.
    enum ActiveHeading: Equatable {
        /// Counted from 0 in the order of the outline.
        case heading(Int)
        /// No heading starts above the reader's place.
        case none
        /// The core works on a frame: the caller keeps what it has and
        /// asks again.
        case busy
    }

    /// The last heading that starts above a line a little below the top
    /// of the part of the view that shows. The line is where the web page
    /// has it. A heading right at the start of the document is that
    /// heading from the start.
    func activeHeading() -> ActiveHeading {
        guard hasDocument else { return .none }
        let busy = -2, none = -1
        var heading = mdcore_heading_at(ctx, scrollY + topInset + Self.activeHeadingLine)
        if heading == none {
            // No heading starts above the line yet. The first heading
            // starts in the lead range when a heading does (one more can
            // start in it too): it is then the reader's from the top of
            // the page down to it, as in the web page.
            let lead = mdcore_heading_at(ctx, page.frame.minY + Self.leadHeadingReach)
            heading = lead >= 0 ? 0 : lead
        }
        if heading == busy { return .busy }
        return heading >= 0 ? .heading(heading) : .none
    }

    /// The numbers of the web page's rule (`computeActiveHeadingID`), as
    /// points of the view: they do not grow with the size of the text,
    /// which they do in the web page.
    private static let activeHeadingLine: CGFloat = 20
    private static let leadHeadingReach: CGFloat = 80

    /// Scrolls to the top of the page.
    func scrollToTop() {
        endScrollAnimation()
        scroll(toY: topScrollY)
        setNeedsDraw()
    }

    /// The footnote that a point of the view is on: the number of a
    /// reference, or (`isDefinition`) the mark of the text of a footnote.
    fileprivate func note(at point: NSPoint) -> (number: Int, isDefinition: Bool)? {
        var number = 0
        var isDefinition = false
        guard mdcore_note_at(ctx, point.x, point.y, &number, &isDefinition) else { return nil }
        return (number, isDefinition)
    }

    /// A click on the page (the button went down and up at one place). A
    /// click on the number of a footnote goes to the text of that
    /// footnote, and a click on the number mark of that text goes back to
    /// where the reader was, or to its first reference. In Edit mode only
    /// with Command, because a click there puts the caret. `note` is the
    /// footnote that the point was on when the button went down: in Edit
    /// mode the caret is there after that, and a number with the caret in
    /// it shows as its source, which is no number to find.
    fileprivate func click(on note: (number: Int, isDefinition: Bool)?, link: String?, at point: NSPoint,
                           withCommand: Bool, inNewTab: Bool = false, onImage: Bool = false) {
        hideNoteBubble()
        // In Edit mode a click on a picture opens what changes it.
        if onImage, isEditable, !withCommand, !inNewTab, note == nil, showImagePopover(at: point) { return }
        // In Edit mode a click puts the caret; with Command it follows.
        // The middle button puts no caret: it opens in the two modes.
        guard !isEditable || withCommand || inNewTab else { return }
        guard let note else {
            // The link that the button went down on. Not the one under
            // the pointer now: in Edit mode the press put the caret in
            // the link, its marks show, and its text is at another place.
            // In Read mode Command asks for a new tab; in Edit mode it is
            // what makes the click open the link.
            if let link { linkActivated?(link, inNewTab || (withCommand && !isEditable)) }
            return
        }
        // A key scroll in progress would go on from the new place.
        endScrollAnimation()
        let number = note.number
        if note.isDefinition {
            if let back = noteReturns.removeValue(forKey: number) {
                scroll(toY: back)
                setNeedsDraw()
                return
            }
            scroll(toNote: number, reference: true)
        } else if scroll(toNote: number, reference: false) == nil {
            // An inline footnote has its text only at its number: the
            // click shows it there, with no wait.
            noteBubbleNumber = number
            showNoteBubble(number, at: point)
        }
    }

    /// Goes to the text of a footnote, or to its first reference, and
    /// gives its top. Nil for an inline footnote, which has no text of its
    /// own.
    @discardableResult
    private func scroll(toNote number: Int, reference: Bool) -> CGFloat? {
        var target = 0.0
        guard mdcore_note_top(ctx, number, reference ? 1 : 0, &target) else { return nil }
        // From its text the reader goes back here.
        if !reference { noteReturns[number] = scrollY }
        // The page can have another height with that part laid out.
        updatePageArea()
        scroll(toY: target - topInset - Self.noteRoom)
        setNeedsDraw()
        return target
    }

    /// Waits until the core has all of a document that loads in two
    /// steps, as a click does: an accessibility client then reads or
    /// follows a note or a link of the whole document.
    func finishLoadingForAccessibility() {
        finishLoading()
    }

    /// Follows a link for an accessibility client, as a click in Read
    /// mode does.
    func followLinkForAccessibility(_ target: String) -> Bool {
        guard hasDocument, let linkActivated else { return false }
        linkActivated(target, false)
        return true
    }

    /// Goes to the text of a footnote for an accessibility client, as a
    /// click on its number does, and gives its top on the page.
    func showNoteForAccessibility(_ number: Int) -> CGFloat? {
        guard hasDocument else { return nil }
        endScrollAnimation()
        return scroll(toNote: number, reference: false)
    }

    /// Lays out a block and scrolls to a range of its text when it does
    /// not show: an accessibility client goes to a link in it.
    func showRangeForAccessibility(_ block: Int, cell: Int, from: Int, to: Int) {
        guard layOutForAccessibility(block) else { return }
        // All of its lines: a long link has more than the first guess.
        var rects = [mdcore_rect](repeating: mdcore_rect(), count: 8)
        var count = mdcore_block_range_rects(ctx, block, cell, from, to, &rects, rects.count)
        if count > rects.count {
            rects = [mdcore_rect](repeating: mdcore_rect(), count: count)
            count = min(mdcore_block_range_rects(ctx, block, cell, from, to, &rects, rects.count), rects.count)
        }
        guard count > 0 else { return }
        let top = rects[0].y, bottom = rects[count - 1].y + rects[count - 1].height
        reveal(top: top, height: bottom - top, room: Self.headingRoom)
        revealSideways(block, cell: cell, from: from, to: to)
        setNeedsDraw()
    }

    /// Room above the block that a click on a footnote goes to.
    private static let noteRoom: CGFloat = 24

    /// A pointer event on the page. `point` is in page coordinates, which
    /// are the core's document space. phase: 0 = down, 1 = drag, 2 and 3 =
    /// the down of a double and of a triple click (`mdcore_mouse`).
    fileprivate func pointer(at point: NSPoint, phase: Int32) {
        // A press in the panel of front matter while a value is open
        // leaves the keys in its field: the text of the document does not
        // get them, and shows no caret and no marks at it, for a press
        // that is not in it.
        let staysInField = frontField != nil && mdcore_front_has(ctx, point.x, point.y)
        if phase != 1, !staysInField { window?.makeFirstResponder(self) }
        mdcore_mouse(ctx, point.x, point.y, phase)
        if isEditable, phase == 0 {
            _ = takeCaret(at: point)
            updateCaretIndicator()
        } else if isEditable, hasCaret {
            // A drag moves the caret with the end of the selection, and
            // the caret does not show while text is selected.
            updateCaretIndicator()
        }
        noteFormatting()
        setNeedsDraw()
    }

    /// The press of the right button selects the word at the point, as in
    /// a text view, unless the selection has the point.
    fileprivate func selectWord(at point: NSPoint) {
        finishLoading()
        // Text that an input method did not make final ends, as with a
        // press of the left button: the selection can go to another place.
        if isEditable, hasCaret { caretWasSet() }
        mdcore_select_word(ctx, point.x, point.y)
        if isEditable, hasCaret { updateCaretIndicator() }
        noteFormatting()
        setNeedsDraw()
    }

    /// Edit Mode copies the Markdown source of the selection, as the web
    /// editor does; Read mode copies as the web reader does: the source
    /// lines of whole blocks, the page text inside one block. One
    /// plain-text type.
    /// A host with no menu bar (a Quick Look preview) has no Edit menu
    /// that gives Select All and Copy their keys: the page with the
    /// keyboard takes them itself.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if appParts == nil, event.type == .keyDown, window?.firstResponder === self,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a": selectAll(nil); return true
            case "c": copy(nil); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    @objc func copy(_ sender: Any?) {
        finishLoading()
        guard let text = isEditable ? selectedSource : readerCopy else { return }
        putOnPasteboard(text)
    }

    /// The item of the Edit menu that the web reader has: the text that
    /// the page shows. Off in Edit Mode, as in the web editor.
    @objc func copyAsPlainText(_ sender: Any?) {
        finishLoading()
        guard !isEditable, let text = selectedText else { return }
        putOnPasteboard(text)
    }

    @discardableResult
    private func putOnPasteboard(_ text: String, _ pasteboard: NSPasteboard = .general) -> Bool {
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    /// Find in the native page: the core finds the matches in the text
    /// that the page shows (in the Markdown source, when the view shows
    /// that) and gives them their highlight; the view goes
    /// to the match that the reader is at when it is not all in view. An
    /// empty query takes the highlights away. The result has no place:
    /// the scroll is done here.
    func find(_ query: String, backwards: Bool, mode: SearchMode) -> FindResult {
        // The matches of all of the document, not of its first part.
        finishLoading()
        isFinding = !query.isEmpty
        var index = 0, total = 0
        var top = 0.0, height = 0.0
        // The match that the view goes to has the bounce of the system's
        // find indicator, but not for a reader who asked for less motion.
        let bounce = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let placed = query.withCString {
            mdcore_find(ctx, $0, query.utf8.count, mode == .beginsWith, backwards, bounce, &index, &total, &top, &height)
        }
        // The page can have another height with that part laid out.
        updatePageArea()
        if placed {
            reveal(top: top, height: height, room: visibleHeight / 3)
        }
        // The frames of the bounce come from the render loop.
        setNeedsDraw()
        return FindResult(top: nil, bottom: nil, index: index, total: total)
    }

    /// True while the page has the matches of a search.
    private var isFinding = false
    /// Called after a change of the text while the page has the matches
    /// of a search: the match that the reader is at, and how many there
    /// are now.
    var findCountDidChange: ((FindResult) -> Void)?

    private func noteFindCount() {
        guard isFinding, let findCountDidChange else { return }
        var index = 0, total = 0
        mdcore_find_count(ctx, &index, &total)
        findCountDidChange(FindResult(top: nil, bottom: nil, index: index, total: total))
    }

    /// Command goes down or up over a link in Edit mode: the cursor says
    /// if a click opens the link.
    override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        updatePointerShape()
    }

    override func selectAll(_ sender: Any?) {
        finishLoading()
        mdcore_select_all(ctx)
        updatePageArea()
        noteFormatting()
        setNeedsDraw()
    }

    private enum Key {
        static let space: UInt16 = 49
        static let home: UInt16 = 115
        static let pageUp: UInt16 = 116
        static let escape: UInt16 = 53
        static let end: UInt16 = 119
        static let pageDown: UInt16 = 121
        static let downArrow: UInt16 = 125
        static let upArrow: UInt16 = 126
    }

    override func keyDown(with event: NSEvent) {
        // A key can change the text.
        finishLoading()
        hideNoteBubble()
        if isEditable {
            // Escape leaves Edit mode, also before a click gave a caret.
            // Not while an input method has text that is not final: the
            // key is the input method's, to take that text back.
            if event.keyCode == Key.escape, markedText == nil {
                cancelOperation(nil)
                return
            }
            if hasCaret {
                // Command-Shift-K takes the lines of the caret out. The
                // system's key bindings have no command for it.
                let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
                if modifiers == [.command, .shift], event.charactersIgnoringModifiers?.lowercased() == "k" {
                    deleteLines()
                    return
                }
                // Through the system's text input: an input method, the
                // dead keys, and the key bindings of the reader give
                // text and commands (`NSTextInputClient` below).
                interpretKeyEvents([event])
                return
            }
        }
        switch event.keyCode {
        case Key.pageDown: scrollPageDown(nil)
        case Key.space: event.modifierFlags.contains(.shift) ? scrollPageUp(nil) : scrollPageDown(nil)
        case Key.pageUp: scrollPageUp(nil)
        // With Command, as the Go menu has them, for a key that the menu
        // did not take.
        case Key.downArrow: event.modifierFlags.contains(.command) ? scrollToEndOfDocument(nil) : scrollLineDown(nil)
        case Key.upArrow: event.modifierFlags.contains(.command) ? scrollToBeginningOfDocument(nil) : scrollLineUp(nil)
        case Key.home: scrollToBeginningOfDocument(nil)
        case Key.end: scrollToEndOfDocument(nil)
        default: super.keyDown(with: event)
        }
    }

    // The scroll actions of the Go menu, which takes its key equivalents
    // before `keyDown` gets them. Each goes from the place that a scroll
    // in progress goes to, so fast key presses add up.

    override func scrollLineUp(_ sender: Any?) { animateScroll(toY: scrollTarget - 48) }
    override func scrollLineDown(_ sender: Any?) { animateScroll(toY: scrollTarget + 48) }
    override func scrollPageUp(_ sender: Any?) { animateScroll(toY: scrollTarget - (visibleHeight - 60)) }
    override func scrollPageDown(_ sender: Any?) { animateScroll(toY: scrollTarget + (visibleHeight - 60)) }
    override func scrollToBeginningOfDocument(_ sender: Any?) {
        animateScroll(toY: topScrollY, toFixedPlace: true)
    }

    override func scrollToEndOfDocument(_ sender: Any?) {
        // The end of all of the document, not of its first part.
        finishLoading()
        // The end of the document at its real height, not at an estimate.
        mdcore_layout_end(ctx)
        updatePageArea()
        animateScroll(toY: .greatestFiniteMagnitude, toFixedPlace: true)
    }
}

/// The system's check box, on a task of the page. Only the cursor is its
/// own: the arrow on all of the button, also where its frame reaches the
/// start of the item's text.
private final class TaskCheckBox: NSButton {
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
}

/// The address of the link under the pointer, in the lower left corner of
/// the page, as a browser shows it: one line, cut in its middle when it is
/// longer than the view. It takes no click.
private final class LinkAddressView: NSVisualEffectView {
    private let label = NSTextField(labelWithString: "")
    private static let margin: CGFloat = 8
    private static let padding = NSSize(width: 8, height: 4)

    nonisolated override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        material = .menu
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.masksToBounds = true
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingMiddle
        addSubview(label)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The pointer goes through it to the page.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Shows a text at the lower left of `area`, which is flipped.
    func show(_ text: String, in area: NSRect) {
        if label.stringValue != text { label.stringValue = text }
        isHidden = false
        place(in: area)
    }

    /// Puts the text that shows at the lower left of `area`.
    func place(in area: NSRect) {
        guard !isHidden else { return }
        let fitted = label.fittingSize
        let widest = max(area.width - 2 * Self.margin - 2 * Self.padding.width, 40)
        let size = NSSize(width: min(fitted.width, widest), height: fitted.height)
        label.frame = NSRect(origin: NSPoint(x: Self.padding.width, y: Self.padding.height), size: size)
        frame = NSRect(
            x: area.minX + Self.margin,
            y: area.maxY - Self.margin - size.height - 2 * Self.padding.height,
            width: size.width + 2 * Self.padding.width,
            height: size.height + 2 * Self.padding.height
        )
    }
}

/// The view of the Metal layer that the core draws the page into. It is in
/// the scroll view's page, over the part that shows
/// (`NativeRendererView.placeCanvas`). The system covers the strip under
/// the toolbar and the tab bar with the content of the scroll view only:
/// a layer behind the scroll view showed through the tab bar.
private final class PageCanvas: NSView {
    nonisolated override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // Metal gives the layer its pictures; AppKit never draws it.
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func makeBackingLayer() -> CALayer {
        let layer = CAMetalLayer()
        // Three: one on the screen, one that the compositor has, and one to
        // draw into. With two, each frame of a scroll waited for the
        // compositor to give the one before back, up to a refresh. The
        // frames come one for each refresh (`NativeRenderLoop`), so the
        // third adds no frame of delay; it costs one more image of the
        // view's size (about 15 MB for a window of 1,100 by 820 points).
        layer.maximumDrawableCount = 3
        // Transparent: the scroll view's background behind it paints the
        // page color (`NativeRendererView.applyStyle`).
        layer.isOpaque = false
        return layer
    }

    override func updateLayer() {}

    /// The page area under it takes the pointer.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The block that the pills of the page are on (`BlockGlassHUD`): its
/// kind and number, its frame in the page's coordinates, what the pills
/// show for it, and the layout that the frame is of (`layoutRevision`). A
/// scroll converts the frame again, with no call of the core.
private struct PillTarget: Equatable {
    var isDiagram: Bool
    var id: Int
    var frame: NSRect
    var level = "100%"
    var wrapped = false
    /// Of code in a fence: the name of its language, as the pill shows it.
    var language: String?
    var revision: Int
}

/// The scroll view's document view: an empty area as tall as the page. It
/// draws nothing; it gives the scroll view a size to scroll and takes the
/// pointer events of the page.
private final class PageArea: NSView {
    weak var owner: NativeRendererView?

    nonisolated override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        // For the cursor (`updatePointerShape`). `.inVisibleRect` follows
        // the size of the page, so the area is added one time.
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self
        ))
        // A picture that is dragged to the page in Edit Mode goes into
        // the document, as a pasted one does.
        registerForDraggedTypes([.fileURL, .png, .tiff])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // Only a move of the pointer moves the caret of a drag.
    override func wantsPeriodicDraggingUpdates() -> Bool { false }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        owner?.imageDragEntered(sender)
        return draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        owner?.imageDrag(movedTo: convert(sender.draggingLocation, from: nil)) ?? []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { owner?.imageDragEnded() }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        owner?.dropImage(sender, at: convert(sender.draggingLocation, from: nil)) ?? false
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) { owner?.imageDragEnded() }

    // An accessibility client reads the page as a document of elements
    // (`PageAccessibility`); its own views (the check boxes of tasks, the
    // scroll views of code) are not in it, as their blocks say what they
    // do. The button of the front matter panel is, and the field of a
    // value that the reader changes in it. In Edit Mode the page is a text
    // area of the source (`SourceAccessibility`).
    private var source: SourceAccessibility? {
        guard let owner, owner.isEditable else { return nil }
        return owner.sourceAccessibility
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { source != nil ? .textArea : .group }
    override func accessibilityRoleDescription() -> String? {
        if source != nil { return NSAccessibility.Role.textArea.description(with: nil) }
        return NSLocalizedString("Document", comment: "VoiceOver: the kind of the native page, which has the blocks of the document")
    }
    private var frontControls: [NSView] {
        guard let owner else { return [] }
        return [owner.frontDisclosure, owner.frontField?.field].compactMap { $0 }.filter { !$0.isHidden }
    }
    override func accessibilityChildren() -> [Any]? {
        guard let owner else { return [] }
        return source != nil ? frontControls : frontControls + owner.pageAccessibility.children
    }
    override func accessibilityCustomRotors() -> [NSAccessibilityCustomRotor] {
        source?.rotors ?? owner?.pageAccessibility.rotors ?? []
    }
    nonisolated override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        nonisolated(unsafe) var found: Any?
        MainActor.assumeIsolated {
            // The controls of the front matter, as AppKit finds them.
            for control in frontControls {
                guard let window = control.window else { continue }
                let inWindow = window.convertPoint(fromScreen: point)
                if control.convert(control.bounds, to: nil).contains(inWindow) {
                    found = control.accessibilityHitTest(point) ?? control
                    return
                }
            }
            if source == nil { found = owner?.pageAccessibility.element(atScreen: point) }
        }
        return found ?? self
    }

    override func isAccessibilityFocused() -> Bool {
        source != nil && window?.firstResponder === owner
    }
    override func accessibilityValue() -> Any? { source?.source ?? super.accessibilityValue() }
    override func accessibilityNumberOfCharacters() -> Int { source?.length ?? 0 }
    override func accessibilitySelectedTextRange() -> NSRange { source?.selectedRange ?? NSRange(location: 0, length: 0) }
    override func setAccessibilitySelectedTextRange(_ range: NSRange) { source?.select(range) }
    override func accessibilitySelectedText() -> String? {
        guard let source else { return nil }
        return source.string(for: source.selectedRange)
    }
    override func accessibilityInsertionPointLineNumber() -> Int { source?.insertionLine ?? 0 }
    override func accessibilityVisibleCharacterRange() -> NSRange { source?.visibleRange ?? NSRange(location: 0, length: 0) }
    override func accessibilityString(for range: NSRange) -> String? { source?.string(for: range) }
    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        source?.string(for: range).map { NSAttributedString(string: $0) }
    }
    override func accessibilityRange(for index: Int) -> NSRange {
        source?.range(for: index) ?? NSRange(location: NSNotFound, length: 0)
    }
    override func accessibilityRange(for point: NSPoint) -> NSRange {
        source?.range(at: point) ?? NSRange(location: NSNotFound, length: 0)
    }
    override func accessibilityFrame(for range: NSRange) -> NSRect { source?.frame(for: range) ?? .zero }
    override func accessibilityLine(for index: Int) -> Int { source?.line(for: index) ?? 0 }
    override func accessibilityRange(forLine line: Int) -> NSRange {
        source?.range(forLine: line) ?? NSRange(location: NSNotFound, length: 0)
    }

    override func mouseEntered(with event: NSEvent) { owner?.updatePointerShape() }
    /// The pointer is on no footnote of the page now, on no table, and
    /// on no diagram, and the cursor of the page does not go with it.
    override func mouseExited(with event: NSEvent) {
        owner?.pointerLeftPage()
        owner?.hoverTable(at: nil)
        owner?.hoverFigure(nil)
        owner?.dropPageCursor()
    }
    override func mouseMoved(with event: NSEvent) { owner?.updatePointerShape() }

    override func mouseDown(with event: NSEvent) {
        owner?.finishLoading()
        // Control and a click on a link is the click for its menu.
        if event.modifierFlags.contains(.control), let menu = menu(for: event) {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        // In Read mode a press on the drawing of a diagram moves it, as in
        // the web page: no selection starts there.
        if let owner, !owner.isEditable, let figure = owner.figure(at: point) {
            // The view takes the keys, as for each other press (a search
            // field keeps them otherwise), with no selection.
            window?.makeFirstResponder(owner)
            owner.pointerLeftPage()
            owner.figureDrag = (figure.block, event.locationInWindow)
            owner.updatePointerShape()
            if event.clickCount == 2 { owner.doubleClickFigure(figure.block, at: point) }
            return
        }
        // A press on the edge of a column of a table moves the edge: no
        // selection starts there. The second press of a double click
        // gives the column the width of its name.
        if let owner, let edge = owner.columnEdge(at: point) {
            window?.makeFirstResponder(owner)
            owner.pointerLeftPage()
            if event.clickCount == 2 {
                owner.setColumn(edge, width: nil)
            } else {
                owner.columnDrag = (edge, event.locationInWindow.x, true)
                owner.showColumnEdge(edge)
            }
            owner.updatePointerShape()
            return
        }
        downPoint = point
        // Before the caret goes there (see `click`).
        downNote = owner?.note(at: point)
        downLink = downNote == nil ? owner?.link(at: point) : nil
        // The title of an alert that folds: each press on it opens or
        // closes the alert, also the second one of a fast pair, which
        // selects no word there.
        downOnFold = downNote == nil && downLink == nil && owner?.isFoldTitle(at: point) == true
        // A press is no wait on a number: no bubble comes up in a drag.
        owner?.pointerLeftPage()
        // In Edit mode a press on a picture puts no caret: a click there
        // opens what changes the picture, and the marks of a link around
        // it must not show and move it before the button goes up. The
        // press starts a selection only when the pointer moves.
        // In Edit mode a press on a value of front matter opens the field
        // that changes it, with the caret at the point. The text of the
        // document does not get the keys between the press and the
        // field. The core gets the press too: a drag from here selects
        // rows of the panel.
        if owner?.editFrontValue(at: point) == true { return }
        downOnImage = owner?.editsImage(at: point) ?? false
        if downOnImage {
            // The view takes the keys, as for each other press.
            window?.makeFirstResponder(owner)
        } else {
            // The second click of a double click selects a word, the
            // third one a paragraph.
            owner?.pointer(at: point, phase: event.clickCount >= 2 && !downOnFold ? Int32(min(event.clickCount, 3)) : 0)
        }
    }

    /// The button went down on a picture in Edit mode, and the press was
    /// not given to the core as the start of a selection.
    private var downOnImage = false
    /// The button went down on the title of an alert that folds, in Read
    /// mode, and no drag started from there.
    private var downOnFold = false

    /// Where the button went down, for a click (a mouse up at that place),
    /// and the footnote that was at that point then.
    private var downPoint: NSPoint?
    private var downNote: (number: Int, isDefinition: Bool)?
    private var downLink: String?

    /// The last drag event, repeated by a timer while the button is down:
    /// AppKit sends no drag events for a pointer that does not move, and a
    /// pointer held past the top or the bottom must keep the page scrolling.
    private var lastDrag: NSEvent?
    private var dragTimer: Timer?

    override func mouseDragged(with event: NSEvent) {
        // A drag that comes back to where it started is no click.
        let point = convert(event.locationInWindow, from: nil)
        if let owner, let drag = owner.figureDrag {
            // The page coordinates move with a scroll; the window's do not.
            // The window's go up, the page's down.
            let now = event.locationInWindow
            owner.figureDrag = (drag.block, now)
            owner.panFigure(drag.block, by: now.x - drag.last.x, drag.last.y - now.y)
            return
        }
        if let owner, owner.columnDrag != nil {
            owner.dragColumn(to: event.locationInWindow.x)
            return
        }
        if let down = downPoint, abs(point.x - down.x) + abs(point.y - down.y) >= 3 {
            downNote = nil
            downLink = nil
            downOnFold = false
            // A drag from a value whose field is open, or from another
            // place of the panel while one is: the field closes with its
            // value kept, and the drag selects rows of the panel.
            if owner?.frontField != nil { owner?.endFrontValue(commit: true) }
            // A drag from a picture selects from where it started.
            if downOnImage {
                downOnImage = false
                owner?.pointer(at: down, phase: 0)
            }
        }
        // A press on a picture that did not move far is no drag yet: the
        // core did not get its start.
        guard !downOnImage else { return }
        lastDrag = event
        extendSelection()
        guard dragTimer == nil else { return }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.extendSelection() }
        }
        RunLoop.main.add(timer, forMode: .common)
        dragTimer = timer
    }

    override func mouseUp(with event: NSEvent) {
        if let owner, owner.figureDrag != nil || owner.columnDrag != nil {
            owner.figureDrag = nil
            owner.columnDrag = nil
            owner.updatePointerShape()
            return
        }
        endDrag()
        let point = convert(event.locationInWindow, from: nil)
        if let down = downPoint, abs(point.x - down.x) + abs(point.y - down.y) < 3 {
            // One click only: the second click of a double click selects
            // a word and opens nothing again. And not with Control, which
            // is the click for a menu.
            let opens = (event.clickCount == 1 || downOnFold) && !event.modifierFlags.contains(.control)
            owner?.click(on: downNote, link: opens ? downLink : nil, at: point,
                         withCommand: event.modifierFlags.contains(.command), onImage: opens && downOnImage)
            // A plain click on nothing that opens: the title of an alert
            // that folds opens and closes it.
            if opens, downOnFold, !event.modifierFlags.contains(.command) {
                owner?.toggleFold(at: point)
            }
            // The second click of a double click on a picture.
            if event.clickCount == 2 { owner?.doubleClick(at: point) }
        }
        downOnImage = false
        downPoint = nil
        downNote = nil
        downLink = nil
    }

    // The middle button on a link: a new tab, as in a browser.
    private var middleDown: (point: NSPoint, link: String)?

    // A press of the right button, or of another one, is a press too:
    // the bubble of a footnote and the address of a link go.
    override func rightMouseDown(with event: NSEvent) {
        owner?.pointerLeftPage()
        super.rightMouseDown(with: event)
    }

    override func otherMouseDown(with event: NSEvent) {
        owner?.pointerLeftPage()
        let point = convert(event.locationInWindow, from: nil)
        guard event.buttonNumber == 2, let link = owner?.link(at: point) else {
            middleDown = nil
            super.otherMouseDown(with: event)
            return
        }
        middleDown = (point, link)
    }

    /// A drag that comes back to where it started is no click, as with
    /// the left button.
    override func otherMouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let down = middleDown, abs(point.x - down.point.x) + abs(point.y - down.point.y) >= 3 {
            middleDown = nil
        }
        super.otherMouseDragged(with: event)
    }

    override func otherMouseUp(with event: NSEvent) {
        defer { middleDown = nil }
        guard event.buttonNumber == 2, let down = middleDown else {
            super.otherMouseUp(with: event)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        if abs(point.x - down.point.x) + abs(point.y - down.point.y) < 3 {
            owner?.click(on: nil, link: down.link, at: point, withCommand: false, inNewTab: true)
        }
    }

    // No `scrollWheel` here: AppKit turns off responsive scrolling for a
    // document view that has one (`isCompatibleWithResponsiveScrolling`),
    // and the page then moves on the main thread with each event. The
    // wheel that zooms a diagram is the window monitor's
    // (`NativeRendererView.zoomFigureByWheel`).

    /// A pinch that begins over a diagram zooms it at the pointer, as the
    /// web page takes a pinch there (as a wheel with Control); one that
    /// begins elsewhere zooms the page. The gesture keeps that owner to
    /// its end (`NativeRendererView.pinch`). An override of `magnify`
    /// keeps responsive scrolling (measured: the class stays
    /// `isCompatibleWithResponsiveScrolling`).
    override func magnify(with event: NSEvent) {
        guard let owner else { return super.magnify(with: event) }
        owner.pinch(phase: event.phase, magnification: event.magnification,
                    at: convert(event.locationInWindow, from: nil))
    }

    /// The menu of the link under the pointer, else the menu of the
    /// text (the right button, or Control and a click).
    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        if let link = owner?.link(at: point), let menu = owner?.linkMenu?(link) { return menu }
        // The view takes the keys, as for each other press: the system's
        // items of the menu (Writing Tools, Services) ask the first
        // responder for the selection.
        if let owner { window?.makeFirstResponder(owner) }
        // As in a text view: the word under the pointer is what the
        // menu is for, unless the selection has the point.
        // The cell of a table under the pointer, before the selection
        // changes: a caret that goes to a cell can scroll a wide table
        // under the pointer.
        let cell = owner?.tableCell(at: point)
        owner?.selectWord(at: point)
        return owner?.textMenu(at: point, tableCell: cell) ?? super.menu(for: event)
    }

    /// A view that leaves its window in the middle of a drag gets no mouse up.
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { endDrag() }
    }

    private func endDrag() {
        dragTimer?.invalidate()
        dragTimer = nil
        lastDrag = nil
        // A drag of a diagram that got no mouse up ends too: the next
        // press on text selects.
        owner?.figureDrag = nil
        owner?.columnDrag = nil
    }

    /// Scrolls when the drag is outside the visible part, then moves the
    /// end of the selection to the pointer.
    private func extendSelection() {
        guard let event = lastDrag else { return }
        autoscroll(with: event)
        owner?.pointer(at: convert(event.locationInWindow, from: nil), phase: 1)
    }
}

// MARK: - Edit mode: text input

extension NativeRendererView: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case let action where GoMenuKeys.has(action):
            // The Go menu has the arrow keys, and takes them before
            // `keyDown`. With a caret they are the caret's: an item that
            // is off lets its key through.
            return !(isEditable && hasCaret)
        case #selector(cut(_:)):
            return isEditable && hasCaret && mdcore_has_selection(ctx)
        case #selector(copy(_:)), #selector(startSpeaking(_:)):
            return mdcore_has_selection(ctx)
        case #selector(stopSpeaking(_:)):
            return Self.speech?.isSpeaking == true
        case #selector(copyAsPlainText(_:)):
            return !isEditable && mdcore_has_selection(ctx)
        case #selector(paste(_:)):
            return isEditable && hasCaret
        // Also before a click in the text: a task that was set is a step.
        case #selector(undo(_:)):
            return isEditable && mdcore_can_undo(ctx)
        case #selector(redo(_:)):
            return isEditable && mdcore_can_redo(ctx)
        default:
            return true
        }
    }
}

// MARK: - The menu of the text: the system's items for selected text

extension NativeRendererView: NSServicesMenuRequestor {
    /// The menu of the right button on text, made of the items of the
    /// system that a text view has, each with the system's own action.
    /// For selected text: Look Up, Translate, Search With (the engine of
    /// the system), Share, Writing Tools, Speech, and what the system adds
    /// itself (Ask Siri, Services). Read mode has Copy and Copy as Plain
    /// Text; Edit Mode has Cut, Copy, and Paste, and the groups of the web
    /// editor's menu: the Format menu, the inline styles, the code blocks,
    /// and Insert Table, and on a cell of a table the edits of its row and
    /// its column. `point` is in page coordinates. Nil for a menu with no
    /// item.
    /// Copy and Copy as Plain Text for a host with no menu bar to copy
    /// the items from (a Quick Look preview).
    private func plainMenuItem(action: Selector) -> NSMenuItem? {
        let title: String
        switch action {
        case #selector(copy(_:)): title = NSLocalizedString("Copy", comment: "Context menu item")
        case #selector(copyAsPlainText(_:)): title = NSLocalizedString("Copy as Plain Text", comment: "Context menu item")
        default: return nil
        }
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    fileprivate func textMenu(at point: NSPoint, tableCell: mdcore_table_cell? = nil) -> NSMenu? {
        var selected: String?
        if mdcore_has_selection(ctx) {
            finishLoading()
            selected = selectedText
        }
        guard isEditable || selected != nil || tableCell != nil else { return nil }
        // The edit commands of the Edit menu; only those that do
        // something here, as the menu of a text view has them.
        let edits = [#selector(cut(_:)), #selector(copy(_:)), #selector(copyAsPlainText(_:)), #selector(paste(_:))]
            .compactMap { appParts?.makeContextMenuItem(action: $0) ?? plainMenuItem(action: $0) }
            .filter { validateMenuItem($0) }
        var groups: [[NSMenuItem]] = []
        if let selected { groups += lookUpGroups(selected, at: point) }
        if isEditable {
            let setBlockStyle: (String, String) -> Void = { [weak self] in self?.setBlockStyle($0, language: $1) }
            groups += [
                [appParts?.makeFormatContextMenuItem()].compactMap { $0 },
                edits,
                appParts?.makeFormatContextMenuItems(commands: ["bold", "italic", "strikethrough", "code"]) ?? [],
                EditorBlockStyleItem.codeItems(setBlockStyle),
                [EditorBlockStyleItem.tableItem(setBlockStyle)],
            ]
        } else {
            groups.append(edits)
        }
        if isEditable, let tableCell { groups.append(tableItems(tableCell)) }
        if let tableCell, canExpandTables {
            let item = NSMenuItem(title: NSLocalizedString("Expand Table", comment: "Open a table in full screen"),
                                  action: #selector(expandTableItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = tableCell
            groups.append([item])
        }
        if let selected {
            groups.append([NSSharingServicePicker(items: [selected]).standardShareMenuItem])
            if #available(macOS 15.2, *) { groups.append(NSMenuItem.writingToolsItems) }
            if let speech = appParts?.makeContextMenuItem(containing: #selector(startSpeaking(_:))) { groups.append([speech]) }
        }
        let menu = NSMenu()
        // The items of Writing Tools are in their group above.
        if #available(macOS 15.2, *) { menu.automaticallyInsertsWritingToolsItems = false }
        for group in groups where !group.isEmpty {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            group.forEach { menu.addItem($0) }
        }
        return menu.items.isEmpty ? nil : menu
    }

    /// The cell of a table at `point` of the page, with the edits that
    /// the table has there. Nil for a point that is in no table.
    fileprivate func tableCell(at point: NSPoint) -> mdcore_table_cell? {
        var cell = mdcore_table_cell()
        return hasDocument && mdcore_table_cell_at(ctx, point.x, point.y, &cell) ? cell : nil
    }

    /// The items for a cell of a table: a Row and a Column submenu with
    /// the edits of its row and its column.
    private func tableItems(_ cell: mdcore_table_cell) -> [NSMenuItem] {
        [(NSLocalizedString("Row", comment: "Table context menu submenu"), false),
         (NSLocalizedString("Column", comment: "Table context menu submenu"), true)].map { title, column in
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = tableMenu(cell, column: column)
            return item
        }
    }

    /// The menu of the column (`column`) or the row of a cell of a table:
    /// its edits. The submenus of the menu of the right button, and the
    /// menus of the controls on the edges of the table.
    func tableMenu(_ cell: mdcore_table_cell, column: Bool) -> NSMenu {
        // A cell with no row, from a control of a column: the edits of a
        // column are the same in each row, and the header is always there.
        var cell = cell
        if cell.row < 0 { cell.row = 0 }
        let groups: [[(String, mdcore_table_op_kind)]] = column
            ? [
                [(NSLocalizedString("Add Column Left", comment: "Table context menu item"), MDCORE_TABLE_COLUMN_LEFT),
                 (NSLocalizedString("Add Column Right", comment: "Table context menu item"), MDCORE_TABLE_COLUMN_RIGHT)],
                [(NSLocalizedString("Move Column Left", comment: "Table context menu item of the native editor: the column changes places with the column at its left"), MDCORE_TABLE_COLUMN_MOVE_LEFT),
                 (NSLocalizedString("Move Column Right", comment: "Table context menu item of the native editor: the column changes places with the column at its right"), MDCORE_TABLE_COLUMN_MOVE_RIGHT)],
                [(NSLocalizedString("Delete Column", comment: "Table context menu item"), MDCORE_TABLE_COLUMN_DELETE)],
            ]
            : [
                [(NSLocalizedString("Add Row Above", comment: "Table context menu item"), MDCORE_TABLE_ROW_ABOVE),
                 (NSLocalizedString("Add Row Below", comment: "Table context menu item"), MDCORE_TABLE_ROW_BELOW)],
                [(NSLocalizedString("Move Row Up", comment: "Table context menu item of the native editor: the row changes places with the row above it"), MDCORE_TABLE_ROW_UP),
                 (NSLocalizedString("Move Row Down", comment: "Table context menu item of the native editor: the row changes places with the row below it"), MDCORE_TABLE_ROW_DOWN)],
                [(NSLocalizedString("Delete Row", comment: "Table context menu item"), MDCORE_TABLE_ROW_DELETE)],
            ]
        let menu = NSMenu()
        menu.autoenablesItems = false
        for group in groups {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            for (title, op) in group {
                let item = NSMenuItem(title: title, action: #selector(editTable(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = cell
                item.tag = Int(op.rawValue)
                item.isEnabled = cell.allowed & (1 << Int(op.rawValue)) != 0
                menu.addItem(item)
            }
        }
        return menu
    }

    /// The Expand Table item of the menu of the right button.
    @objc private func expandTableItem(_ sender: NSMenuItem) {
        guard let cell = sender.representedObject as? mdcore_table_cell else { return }
        expandTable(at: cell)
    }

    /// An item of the Row or the Column submenu: its edit, at its cell.
    @objc private func editTable(_ sender: NSMenuItem) {
        guard isEditable, let cell = sender.representedObject as? mdcore_table_cell else { return }
        finishLoading()
        markedText = nil
        if mdcore_table_op(ctx, cell.id, cell.row, cell.column, mdcore_table_op_kind(UInt32(sender.tag))) { didEdit() }
    }

    /// False for a page that only shows its document (a Quick Look
    /// preview): no owner saves a change of Read mode, so a code block
    /// does not offer another language.
    private var changesDocument: Bool { isEditable || documentChangedInReadMode != nil }

    /// Look Up and Translate of the selected text, and the search of the
    /// web with the engine that the reader chose for the system, as the
    /// menu of a text view names it.
    private func lookUpGroups(_ selected: String, at point: NSPoint) -> [[NSMenuItem]] {
        func item(_ title: String, _ action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            return item
        }
        let short = Self.shortTitle(selected)
        let lookUp = item(String(format: NSLocalizedString("Look Up “%@”", comment: "Context menu of the native page: show the dictionary for the selected text"), short),
                          #selector(lookUpSelection(_:)))
        lookUp.representedObject = NSValue(point: point)
        let translate = item(String(format: NSLocalizedString("Translate “%@”", comment: "Context menu of the native page: translate the selected text"), short),
                             #selector(translateSelection(_:)))
        translate.representedObject = NSValue(point: point)
        guard let engine = (UserDefaults.standard.dictionary(forKey: "NSPreferredWebServices")?["NSWebServicesProviderWebSearch"]
                            as? [String: Any])?["NSDefaultDisplayName"] as? String else { return [[lookUp, translate]] }
        let search = item(String(format: NSLocalizedString("Search With %@", comment: "Context menu of the native page: search the web for the selected text; %@ is the search engine"), engine),
                          #selector(searchSelection(_:)))
        return [[lookUp, translate], [search]]
    }

    /// The rectangle of the selected text in the space of the page.
    fileprivate var selectionBounds: NSRect? {
        var x = 0.0, y = 0.0, width = 0.0, height = 0.0
        return mdcore_selection_bounds(ctx, &x, &y, &width, &height) ? NSRect(x: x, y: y, width: width, height: height) : nil
    }

    /// The selected text in a title, as a text view shows it: one line,
    /// at most about 30 characters.
    private static func shortTitle(_ text: String) -> String {
        let line = text.drop { $0.isWhitespace }.prefix(31).prefix { !$0.isNewline }
        let short = line.prefix(30)
        return short.count < line.count ? short.dropLast() + "…" : String(short).trimmingCharacters(in: .whitespaces)
    }

    /// The system's dictionary panel for the selected text. The system
    /// draws the text again over the page as the panel opens, at a
    /// baseline: the one of the first selected character, in a system
    /// font as high as the text of that line. Else at the click.
    @objc private func lookUpSelection(_ sender: NSMenuItem) {
        guard let text = selectedText, let click = (sender.representedObject as? NSValue)?.pointValue else { return }
        var x = 0.0, y = 0.0, height = 0.0
        var font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        var baseline = click
        if mdcore_selection_rect(ctx, &x, &y, &height) {
            let unit = NSFont.systemFont(ofSize: 1)
            font = .systemFont(ofSize: height / (unit.ascender - unit.descender))
            // The page goes down: the baseline is below the top of the bar.
            baseline = NSPoint(x: x, y: y + font.ascender)
        }
        showDefinition(for: NSAttributedString(string: text, attributes: [.font: font]), at: convert(baseline, from: page))
    }

    /// The system's Translate panel for the selected text, at its place.
    /// The panel is of SwiftUI: a view with no content at the start of
    /// the selection shows it, and goes when it closes.
    @objc private func translateSelection(_ sender: NSMenuItem) {
        guard let text = selectedText, let click = (sender.representedObject as? NSValue)?.pointValue else { return }
        let anchor = convert(selectionBounds ?? NSRect(origin: click, size: NSSize(width: 1, height: 1)), from: page)
        translationHost?.removeFromSuperview()
        let host = NSHostingView(rootView: TranslationAnchor(text: text) { [weak self] in
            self?.translationHost?.removeFromSuperview()
            self?.translationHost = nil
        })
        host.frame = anchor
        addSubview(host)
        translationHost = host
    }

    /// The search of the web for the selected text, with the engine that
    /// the reader chose: the service of the system that a text view and
    /// the web view use.
    @objc private func searchSelection(_ sender: NSMenuItem) {
        guard let text = selectedText else { return }
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(rawValue: UUID().uuidString))
        defer { pasteboard.releaseGlobally() }
        putOnPasteboard(text, pasteboard)
        NSPerformService("Search With %WebSearchProvider@", pasteboard)
    }

    /// Edit > Speech > Start Speaking, as in a text view: the selected
    /// text, with the voice and the rate of Spoken Content.
    @objc func startSpeaking(_ sender: Any?) {
        guard let text = selectedText else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.prefersAssistiveTechnologySettings = true
        let speech = Self.speech ?? AVSpeechSynthesizer()
        Self.speech = speech
        speech.stopSpeaking(at: .immediate)
        speech.speak(utterance)
        Self.speaker = self
    }

    @objc func stopSpeaking(_ sender: Any?) {
        Self.speech?.stopSpeaking(at: .immediate)
    }

    /// One voice for the app, as the system's text views have; made when
    /// it first speaks.
    fileprivate static var speech: AVSpeechSynthesizer?
    /// The page that speaks: it stops when it leaves its window, which
    /// takes its Stop Speaking away (`viewDidMoveToWindow`).
    fileprivate static weak var speaker: NativeRendererView?

    // The selected text for the system: Services, Writing Tools, Share.
    // Read mode gives the text that the page shows; Edit Mode gives the
    // Markdown source and takes text back in its place.

    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?,
                                 returnType: NSPasteboard.PasteboardType?) -> Any? {
        let sends = sendType == nil || (sendType == .string && mdcore_has_selection(ctx))
        let takes = returnType == nil || (returnType == .string && isEditable && hasCaret)
        if sends, takes, sendType != nil || returnType != nil { return self }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        finishLoading()
        guard types.contains(.string) else { return false }
        // Edit Mode: the source of the selection, which a service that
        // gives text back replaces (`readSelection`).
        servicePart = isEditable ? selectionPart : nil
        guard let text = isEditable ? servicePart?.text : selectedText else { return false }
        return putOnPasteboard(text, pboard)
    }

    func readSelection(from pboard: NSPasteboard) -> Bool {
        guard let text = pboard.string(forType: .string) else { return false }
        finishLoading()
        // In the place of the text that was sent, while it is still the
        // selection, as a text view puts it in the place of its selection.
        // A service that only read the text keeps no part here: one that
        // gives text back later, after the caret moved, goes to the caret.
        let sent = servicePart
        servicePart = nil
        if let sent, let now = selectionPart, now.start == sent.start, now.text == sent.text {
            return replacePart(at: sent.start, was: sent.text, with: text)
        }
        // A service that read no text: at the caret, as a paste.
        guard isEditable, hasCaret, put(text, typed: false).applied else { return false }
        didEdit()
        return true
    }

    /// Puts a text in the place of a part of the source that a tool read,
    /// as one step of Undo. False, with no change, when the source there
    /// is another one now (`mdcore_replace_part`).
    fileprivate func replacePart(at start: Int, was: String, with text: String) -> Bool {
        finishLoading()
        guard isEditable, hasCaret else { return false }
        var was = was, text = text
        let replaced = was.withUTF8 { old in
            text.withUTF8 { new in
                old.withMemoryRebound(to: CChar.self) { old in
                    new.withMemoryRebound(to: CChar.self) { new in
                        mdcore_replace_part(ctx, start, start + old.count, old.baseAddress, old.count, new.baseAddress, new.count)
                    }
                }
            }
        }
        guard replaced else { return false }
        markedText = nil
        didEdit()
        return true
    }
}

// MARK: - Pictures: a window of its own, and what changes one in Edit mode

/// An image of the page, as the core gives it for a point.
private struct PageImage {
    /// Its place on the page.
    var frame: NSRect
    /// Where all of it is in the text of the document.
    var start: Int
    /// Its address as the source has it, and its alternative text.
    var address: String
    var description: String
    /// Its address is in its own source: a reader can give it another.
    var hasAddress: Bool
    /// It is a tag of raw HTML (`<img>`), not an image of Markdown.
    var isHTML: Bool
}

extension NativeRendererView: @preconcurrency QLPreviewPanelDataSource, @preconcurrency QLPreviewPanelDelegate {
    /// The image at a point of the page, with its Markdown. `nil` for a
    /// point on no image.
    fileprivate func image(at point: NSPoint) -> PageImage? {
        var found = mdcore_image()
        guard hasDocument, mdcore_image_at(ctx, point.x, point.y, &found) else { return nil }
        func text(_ bytes: UnsafePointer<CChar>?, _ length: Int) -> String {
            String(decoding: UnsafeRawBufferPointer(start: bytes, count: bytes == nil ? 0 : length), as: UTF8.self)
        }
        return PageImage(frame: NSRect(x: found.x, y: found.y, width: found.width, height: found.height),
                         start: found.source_start,
                         address: text(found.address, found.address_length),
                         description: text(found.alt, found.alt_length),
                         hasAddress: found.has_address,
                         isHTML: found.html)
    }

    /// True when the page has a picture at a point that a click changes
    /// with its popover: in Edit mode only, and not an image of raw HTML.
    /// A click on that one puts the caret in its block, which then shows
    /// as its source: the tag is changed there as text.
    fileprivate func editsImage(at point: NSPoint) -> Bool {
        guard isEditable, let image = image(at: point) else { return false }
        return !image.isHTML
    }

    /// The file of an address of the document, when it is one of the
    /// folder of the document.
    fileprivate func imageFile(at address: String) -> URL? {
        guard assetBaseURL != nil, let url = MarkdownLinkTarget.url(forHref: address, assetBase: assetBaseURL) else { return nil }
        return MarkdownAssetResolution.fileURL(for: url)
    }

    /// A double click on the page. On a picture in Read mode it shows the
    /// picture in the system's preview panel: larger, with the zoom of
    /// that panel and its button that opens the file in Preview. In Edit
    /// mode a click opens what changes the picture.
    fileprivate func doubleClick(at point: NSPoint) {
        // Not a picture in a link: its first click followed the link.
        guard !isEditable, link(at: point) == nil, let image = image(at: point),
              // Only a file: an image of the web has none to show.
              let file = imageFile(at: image.address), FileManager.default.fileExists(atPath: file.path) else { return }
        // The double click selected the word that the picture is for the text.
        mdcore_select_none(ctx)
        setNeedsDraw()
        previewedImage = (file, image.frame)
        // The panel asks the first responder for what it shows.
        window?.makeFirstResponder(self)
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible { panel.reloadData() } else { panel.makeKeyAndOrderFront(nil) }
    }

    // AppKit calls these three on the main thread, and declares them
    // with no actor.
    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        MainActor.assumeIsolated { previewedImage != nil }
    }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            panel.dataSource = self
            panel.delegate = self
        }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated { previewedImage = nil }
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        previewedImage == nil ? 0 : 1
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        previewedImage.map { $0.file as NSURL }
    }

    /// Where the picture is on the screen: the panel grows from there and
    /// goes back to it.
    func previewPanel(_ panel: QLPreviewPanel!, sourceFrameOnScreenFor item: (any QLPreviewItem)!) -> NSRect {
        guard let frame = previewedImage?.frame, let window else { return .zero }
        return window.convertToScreen(page.convert(frame, to: nil))
    }
}

/// The ring around the picture that the image popover is for.
private final class ImageRingView: NSView {
    /// How far the ring is outside the picture.
    static let outset: CGFloat = 3

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.borderWidth = Self.outset
        layer?.cornerRadius = 9
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // The color comes in `updateLayer`, so it follows the accent color
    // and the appearance.
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.borderColor = NSColor.controlAccentColor.cgColor
    }

    // The page below takes the clicks.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

// MARK: - Front matter: a value that the reader changes

/// The panel of front matter is no text of the document, so it has no
/// caret. In Edit Mode a click on a value puts a text view of the system
/// over it, with no background and with the text at the pixels of the
/// page, for a text and for a sequence (`FrontTagsView`). The page
/// gives the view its room as the reader types, and does not draw the
/// value (`mdcore_front_typing`). The core writes the YAML or the TOML
/// of the new value (`mdcore_set_front_value`). A click out of the view
/// keeps the value, Escape drops it, and Tab and Shift-Tab go to the
/// next value and the one before. Return keeps the value and adds an
/// empty row below it, with a field for the key of a new entry: Return
/// or Tab there writes the entry (`mdcore_add_front_entry`) and opens
/// its value, and a row with no key goes away.
///
/// In the two modes the item of a sequence below the pointer has the
/// background of a token, which the page draws (`mdcore_front_point`),
/// and a control beside the first row closes the panel to that row.
extension NativeRendererView {
    /// The pointer is at a point of the page, or on no part of it.
    fileprivate func hoverFrontItem(at point: NSPoint?) {
        if mdcore_front_point(ctx, Double(point?.x ?? 0), Double(point?.y ?? 0), point != nil) { setNeedsDraw() }
    }

    /// After a new layout: the control that closes the panel is at the
    /// right end of the first row, for a panel of more than one row.
    fileprivate func followFrontDisclosure() {
        var panel = mdcore_front_panel_place()
        guard mdcore_front_panel(ctx, &panel), panel.entries > 1 else {
            frontDisclosure?.removeFromSuperview()
            frontDisclosure = nil
            return
        }
        let button = frontDisclosure ?? {
            let button = NSButton(title: "", target: self, action: #selector(toggleFrontPanel))
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.contentTintColor = .tertiaryLabelColor
            button.setAccessibilityRole(.disclosureTriangle)
            button.setAccessibilityLabel(NSLocalizedString("Properties", comment: ""))
            page.addSubview(button)
            frontDisclosure = button
            return button
        }()
        let name = panel.closed ? "chevron.right" : "chevron.down"
        if button.identifier?.rawValue != name {
            button.identifier = NSUserInterfaceItemIdentifier(name)
            button.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        }
        let side: CGFloat = 16
        let frame = NSRect(x: panel.x - side, y: panel.y + ((panel.line - side) / 2).rounded(),
                           width: side, height: side)
        if button.frame != frame { button.frame = frame }
    }

    @objc private func toggleFrontPanel() {
        var panel = mdcore_front_panel_place()
        guard mdcore_front_panel(ctx, &panel) else { return }
        endFrontValue(commit: true)
        frontClosed = !panel.closed
        UserDefaults.standard.set(frontClosed, forKey: Self.frontClosedKey)
        mdcore_set_front_closed(ctx, frontClosed)
        setNeedsDraw()
        updatePageArea()
        followFrontDisclosure()
    }

    /// Opens the field for the value at a point of the page, with the
    /// caret at the point. False for a point on no value that a reader
    /// can change, and in Read mode.
    fileprivate func editFrontValue(at point: NSPoint) -> Bool {
        guard isEditable, hasDocument else { return false }
        let index = mdcore_front_value_at(ctx, point.x, point.y)
        guard index >= 0, editFrontValue(index), let field = frontField?.field else { return false }
        let character = field.characterIndexForInsertion(at: field.convert(point, from: page))
        field.selectedRange = NSRange(location: character, length: 0)
        // The core gets the press too, with the keys in the field: a drag
        // from here selects rows of the panel.
        mdcore_mouse(ctx, point.x, point.y, 0)
        updateCaretIndicator()
        setNeedsDraw()
        return true
    }

    /// Opens the field for a value by its number. The field that is open
    /// keeps its value first.
    @discardableResult
    fileprivate func editFrontValue(_ index: Int) -> Bool {
        // The keys go from the field before to the new one: the text of
        // the document does not get them between the two, which would
        // show its caret and the marks at it for that time.
        let hadField = frontField != nil
        // A key of a new entry that the core does not write stays in its
        // field, as with Return (`keepFrontKey`).
        if frontKeyIsRefused() {
            NSSound.beep()
            return false
        }
        var value = mdcore_front_value()
        // The entry to open, before the field before keeps its value:
        // that change can make an entry read-only, and the values after
        // it then have another index.
        var entry = mdcore_front_value_of(ctx, index, &value) ? value.entry : -1
        // The key of a new entry before it goes in as an entry: the
        // entries after that one have a number more then.
        let addedAfter = frontField.flatMap { $0.adding ? $0.entry : nil }
        let entries = frontEntryCount()
        endFrontValue(commit: true, givesKeysToPage: false)
        // The change of the field before can have made a new layout.
        updatePageArea()
        if let addedAfter, entry > addedAfter, frontEntryCount() == entries + 1 { entry += 1 }
        let index = frontValueIndex(of: entry, from: index)
        var panel = mdcore_front_panel_place()
        guard isEditable, entry >= 0, let style = coreStyle, mdcore_front_value_of(ctx, index, &value),
              mdcore_front_panel(ctx, &panel) else {
            if hadField { window?.makeFirstResponder(self) }
            return false
        }
        let text = value.text.map {
            String(decoding: UnsafeRawBufferPointer(start: $0, count: value.text_length), as: UTF8.self)
        } ?? ""
        // A view of the page's own for each value, also for one text: a
        // field of the system has its text at another place, and the
        // text moves when the field opens. A text is as wide as the page
        // makes it.
        let field = makeFrontField(panel: panel, style: style, text: value.items ? style.textColor : style.secondaryColor,
                                   width: value.width, plain: !value.items)
        if value.items {
            field.items = text.isEmpty ? [] : text.components(separatedBy: ", ")
        } else {
            field.text = text
        }
        frontField = (field, index, value.height, value.entry, 0, !value.quoted, false)
        field.frame = frontFieldFrame(value, of: field)
        window?.makeFirstResponder(field)
        // The caret after the value, and not all of the value selected.
        field.selectedRange = NSRange(location: field.string.utf16.count, length: 0)
        // The page does not draw the value that the field shows.
        frontValueTyped(opens: true)
        return true
    }

    /// How many entries the front matter has, as the panel shows them.
    private func frontEntryCount() -> Int {
        var panel = mdcore_front_panel_place()
        return mdcore_front_panel(ctx, &panel) ? panel.entries : 0
    }

    /// The number of the value of an entry: `index` when it is still that
    /// value, or -1 for an entry with no value that a reader changes.
    private func frontValueIndex(of entry: Int, from index: Int) -> Int {
        var value = mdcore_front_value()
        if mdcore_front_value_of(ctx, index, &value), value.entry == entry { return index }
        return (0..<mdcore_front_value_count(ctx)).first {
            mdcore_front_value_of(ctx, $0, &value) && value.entry == entry
        } ?? -1
    }

    /// A field of the page's own over the panel, in the page.
    private func makeFrontField(panel: mdcore_front_panel_place, style: NativeRendererStyle, text: NSColor,
                                width: CGFloat, plain: Bool) -> FrontTagsView {
        let field = FrontTagsView(panel: panel, text: text, token: style.tokenColor, tokenHover: style.tokenHoverColor,
                                  width: width, plain: plain) { [weak self] text in
            guard let self else { return 0 }
            return mdcore_front_text_width(self.ctx, text, text.utf8.count)
        }
        field.owner = self
        page.addSubview(field)
        return field
    }

    /// Keeps the value that is open, and opens an empty row below the
    /// value `index` with a field for the key of a new entry.
    @discardableResult
    fileprivate func addFrontEntry(below index: Int) -> Bool {
        var value = mdcore_front_value()
        let entry = mdcore_front_value_of(ctx, index, &value) ? value.entry : -1
        let hadField = frontField != nil
        endFrontValue(commit: true, givesKeysToPage: false)
        updatePageArea()
        var panel = mdcore_front_panel_place()
        var place = mdcore_front_value()
        guard isEditable, entry >= 0, let style = coreStyle, mdcore_front_panel(ctx, &panel),
              mdcore_front_adding(ctx, entry, "", 0) else {
            if hadField { window?.makeFirstResponder(self) }
            return false
        }
        updatePageArea()
        guard mdcore_front_new_key(ctx, &place) else {
            if mdcore_front_adding(ctx, -1, nil, 0) { updatePageArea() }
            if hadField { window?.makeFirstResponder(self) }
            return false
        }
        // The keys are in the color of the text.
        let field = makeFrontField(panel: panel, style: style, text: style.textColor, width: place.width, plain: true)
        frontField = (field, frontValueIndex(of: entry, from: index), place.height, entry, 0, true, true)
        field.frame = frontFieldFrame(place, of: field)
        window?.makeFirstResponder(field)
        drawNow()
        return true
    }

    /// The key of the new entry is kept: the entry goes into the document
    /// and its value opens. A key that the core does not write (one that
    /// the front matter has, or one with a colon) keeps the field open.
    private func keepFrontKey() {
        guard let front = frontField, front.adding else { return }
        let key = front.field.string
        guard !key.trimmingCharacters(in: .whitespaces).isEmpty else {
            endFrontValue(commit: false, closes: true)
            return
        }
        guard commitFrontKey() else {
            NSSound.beep()
            return
        }
        endFrontValue(commit: false, givesKeysToPage: false)
        updatePageArea()
        let index = frontValueIndex(of: front.entry + 1, from: front.index + 1)
        if index < 0 || !editFrontValue(index) { window?.makeFirstResponder(self) }
    }

    /// True when the field of a new entry has a key that the core does
    /// not write (`mdcore_front_entry_line`): one that the front matter
    /// has, or one that the parser would not read back.
    private func frontKeyIsRefused() -> Bool {
        guard let front = frontField, front.adding else { return false }
        let key = front.field.string
        guard !key.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        var line: UnsafePointer<CChar>?
        var length = 0
        return mdcore_front_entry_line(ctx, front.entry, key, key.utf8.count, &line, &length) < 0
    }

    /// The key of the field of a new entry goes into the document as an
    /// entry with no value. False when the core does not write it.
    private func commitFrontKey() -> Bool {
        guard let front = frontField, front.adding else { return false }
        let key = front.field.string
        guard mdcore_add_front_entry(ctx, front.entry, key, key.utf8.count) else { return false }
        didEditAwayFromCaret()
        return true
    }

    /// The text of the document with the entry of the key that the reader
    /// types and did not keep yet: the document does not get it, so the
    /// field stays as it is, and a second fetch has the entry one time.
    /// `counts`: the text can be saved, so Escape then marks the document
    /// as changed; not for a print or an export.
    fileprivate func sourceTextWithFrontKey(counts: Bool = true) -> String {
        let text = sourceText()
        guard let front = frontField, front.adding else { return text }
        let key = front.field.string
        var line: UnsafePointer<CChar>?
        var length = 0
        let at = mdcore_front_entry_line(ctx, front.entry, key, key.utf8.count, &line, &length)
        var bytes = Array(text.utf8)
        guard at >= 0, at <= bytes.count, let line else { return text }
        bytes.insert(contentsOf: UnsafeRawBufferPointer(start: line, count: length), at: at)
        // Escape then drops an entry that the owner has (`endFrontValue`).
        if counts { frontField?.commits += 1 }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// The frame of the field for a value: the rows of the page's value,
    /// from the same point, at whole pixels as the page draws them.
    private func frontFieldFrame(_ value: mdcore_front_value, of field: FrontTagsView) -> NSRect {
        let scale = window?.backingScaleFactor ?? 1
        // A view starts at a whole pixel: its text keeps the rest.
        let x = (value.x * scale).rounded(.down) / scale
        field.shift = value.x - x
        return NSRect(x: x, y: (value.y * scale).rounded() / scale,
                      width: value.width, height: max(field.rowsHeight, value.height))
    }

    /// The field shows another value: the page gives it its room.
    /// `opens`: the field is new. The page then stops drawing the value
    /// in a frame that shows with the field (`drawNow`): with a later
    /// frame the value is there two times, or not at all, for a moment.
    fileprivate func frontValueTyped(opens: Bool = false) {
        guard let front = frontField else { return }
        if front.adding {
            let key = front.field.string
            if mdcore_front_adding(ctx, front.entry, key, key.utf8.count) {
                setNeedsDraw()
                updatePageArea()
                followFrontValue()
            }
            return
        }
        let text = front.field.isPlain ? front.field.string : ""
        // The row of a sequence does not get lower when its view opens.
        let height = max(front.rowHeight, front.field.rowsHeight)
        if mdcore_front_typing(ctx, front.index, text, text.utf8.count, height) {
            if opens { drawNow() } else { setNeedsDraw() }
            updatePageArea()
            followFrontValue()
        }
    }

    /// After a new layout: the value can be at another place (a width, a
    /// zoom, a row above that is higher). The field goes with it, and
    /// goes away with its value.
    fileprivate func followFrontValue() {
        guard let front = frontField else { return }
        var value = mdcore_front_value()
        if front.adding {
            guard mdcore_front_new_key(ctx, &value) else {
                endFrontValue(commit: false)
                return
            }
            let frame = frontFieldFrame(value, of: front.field)
            if front.field.frame != frame { front.field.frame = frame }
            return
        }
        // Also when the index is of another entry now: a change made
        // an entry before this one read-only.
        guard mdcore_front_value_of(ctx, front.index, &value), value.entry == front.entry else {
            // The value that is in the document stays: the reader did
            // not drop it.
            frontField?.commits = 0
            endFrontValue(commit: false)
            return
        }
        let frame = frontFieldFrame(value, of: front.field)
        if front.field.frame != frame { front.field.frame = frame }
    }

    /// The value of the field goes into the document, when it is another
    /// one. The field stays.
    fileprivate func commitFrontValue() {
        // The key of a new entry goes into the document when the reader
        // keeps it, and not while it is typed.
        guard let front = frontField, !front.adding else { return }
        let text = front.field.isPlain ? front.field.string : front.field.items.joined(separator: ", ")
        if mdcore_set_front_value(ctx, front.index, text, text.utf8.count, front.typed) {
            let commits = front.commits + 1
            didEditAwayFromCaret()
            frontField?.commits = commits
        }
    }

    /// The field goes, with its value kept or dropped, and the view takes
    /// the keys when the field had them.
    /// `closes`: no other field opens after this one (a key or a press
    /// ended it), so the page draws the value again in a frame that
    /// shows with the field gone. Only then: a second frame of this kind
    /// in one turn waits for a drawable.
    fileprivate func endFrontValue(commit: Bool, givesKeysToPage: Bool = true, closes: Bool = false) {
        guard let front = frontField else { return }
        if front.adding {
            if commit {
                // A key that the core does not write goes with the field
                // (the keys went to another view): a beep says so.
                if frontKeyIsRefused() { NSSound.beep() } else { _ = commitFrontKey() }
            } else if front.commits > 0 {
                // A fetch gave the owner the text with the entry, which
                // a save can have written: the document without it is
                // another text than that one.
                contentDidChange?()
            }
        } else if commit {
            commitFrontValue()
        } else if front.commits > 0 {
            // The owner asked for the text while the field was open
            // (`fetchMarkdown`), which put the typed value into the
            // document. Those changes go back, so the source is as it
            // was, in its form: the field had the keys, and no other
            // change came after them.
            var changed = false
            for _ in 0..<front.commits where mdcore_undo(ctx) { changed = true }
            if changed { didEditAwayFromCaret() }
        }
        // First: the end of the field's editing comes here again.
        frontField = nil
        // A view that gives the keys away now has them no more.
        let hadKeys = window?.firstResponder === front.field && !front.field.givesKeysAway
        front.field.owner = nil
        front.field.removeFromSuperview()
        // The page draws the value again, or has no new row.
        if front.adding ? mdcore_front_adding(ctx, -1, nil, 0) : mdcore_front_typing(ctx, -1, nil, 0, 0) {
            if closes { drawNow() } else { setNeedsDraw() }
            updatePageArea()
        }
        if hadKeys, givesKeysToPage { window?.makeFirstResponder(self) }
    }

    /// The field ends with a key: Tab, Shift-Tab, and the arrows down
    /// and up go to the value after and before, Return opens a row for a
    /// new entry below, each other end keeps the value and closes. The arrow up in the first value does nothing.
    fileprivate func frontFieldEnded(_ movement: NSTextMovement?) {
        guard let front = frontField else { return }
        let hasNext = front.index + 1 < mdcore_front_value_count(ctx)
        if front.adding {
            switch movement {
            case .return, .tab, .down:
                keepFrontKey()
            case .backtab, .up:
                editFrontValue(front.index)
            case .cancel:
                endFrontValue(commit: false, closes: true)
            default:
                endFrontValue(commit: true, closes: true)
            }
            return
        }
        switch movement {
        case .return:
            // Return adds a row for a new entry below the value.
            addFrontEntry(below: front.index)
        case .tab where hasNext, .down where hasNext:
            editFrontValue(front.index + 1)
        case .backtab where front.index > 0, .up where front.index > 0:
            editFrontValue(front.index - 1)
        case .up:
            break
        case .down:
            // Down from the last value: the start of the text is below.
            endFrontValue(commit: true, closes: true)
            if hasCaret, mdcore_caret_move(ctx, MDCORE_MOVE_DOCUMENT_START, false) { caretDidMove() }
        case .cancel:
            endFrontValue(commit: false, closes: true)
        default:
            endFrontValue(commit: true, closes: true)
        }
    }

}


/// The items of a sequence of front matter, for a reader to change: a
/// text view of the system (its caret, its selection, its input
/// methods) in which each item is one character that draws as the page
/// draws the item, at the same place: its text on a token. The token
/// below the pointer is darker. The text that is no
/// item yet becomes one with a comma or Return, and Backspace takes an
/// item away as it takes a character.
private final class FrontTagsView: NSTextView, NSLayoutManagerDelegate {
    /// The numbers of the panel from the core: the size of its font,
    /// the height of a row, and the token of an item.
    private let panel: mdcore_front_panel_place

    weak var owner: NativeRendererView?
    /// The part of a pixel between the left edge of the view and the
    /// place of the first item on the page.
    var shift: CGFloat = 0 {
        didSet {
            guard shift != oldValue else { return }
            // Text that is no item starts there too.
            if isPlain { textContainer?.lineFragmentPadding = shift }
            needsDisplay = true
        }
    }
    /// True for a value that is one text, with no items: a comma is a
    /// character of it, and Return ends the field.
    let isPlain: Bool
    /// The text of a value that is one text.
    var text: String {
        get { string }
        set {
            textStorage?.setAttributedString(NSAttributedString(string: newValue, attributes: plainAttributes))
            typingAttributes = plainAttributes
        }
    }
    /// True while the view gives the keys to another view.
    private(set) var givesKeysAway = false
    /// The character of the item below the pointer.
    fileprivate private(set) var hovered: Int?
    private let tagFont: NSFont
    private let tagColor: NSColor
    private let tagHoverColor: NSColor
    private let plainColor: NSColor
    /// How wide the page makes a text.
    private let textWidth: (String) -> CGFloat
    private var rowHeight: CGFloat { panel.line }
    /// From the top of a row to the line that its text stands on, as
    /// `line_baseline` of the core.
    private var baseline: CGFloat {
        (rowHeight - (tagFont.ascender - tagFont.descender)) / 2 + tagFont.ascender
    }

    init(panel: mdcore_front_panel_place, text: NSColor, token: NSColor, tokenHover: NSColor, width: CGFloat,
         plain: Bool, textWidth: @escaping (String) -> CGFloat) {
        self.panel = panel
        // The font of code, as the panel has it.
        let font = NSFont.monospacedSystemFont(ofSize: panel.size, weight: .regular)
        tagFont = font
        tagColor = token
        tagHoverColor = tokenHover
        isPlain = plain
        plainColor = text
        self.textWidth = textWidth
        // The last item of a row has no gap after it on the page: that
        // room is no cause for a new row here.
        let gap = plain ? 0 : panel.token_gap
        let container = NSTextContainer(size: NSSize(width: width + gap,
                                                     height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        let manager = FrontTagsLayoutManager()
        manager.addTextContainer(container)
        let storage = NSTextStorage()
        storage.addLayoutManager(manager)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 0), textContainer: container)
        manager.delegate = self
        drawsBackground = false
        textContainerInset = .zero
        isRichText = false
        allowsUndo = false
        isVerticallyResizable = false
        isHorizontallyResizable = false
        focusRingType = .none
        insertionPointColor = text
        // A text view with one look for all of its text takes the look
        // from these, not from the text that it gets.
        self.font = font
        textColor = text
        typingAttributes = plainAttributes
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var plainAttributes: [NSAttributedString.Key: Any] {
        [.font: tagFont, .foregroundColor: plainColor]
    }

    /// The items: each one that is there, and each part between commas
    /// of the text that is no item yet.
    var items: [String] {
        get { items(in: NSRange(location: 0, length: textStorage?.length ?? 0)) }
        set {
            let text = NSMutableAttributedString()
            for item in newValue {
                let attachment = NSTextAttachment()
                let width = textWidth(item)
                attachment.attachmentCell = FrontTagCell(
                    item: item, font: tagFont, text: plainColor, token: tagColor, tokenHover: tagHoverColor,
                    width: width, panel: panel, baseline: baseline)
                text.append(NSAttributedString(attachment: attachment))
            }
            text.addAttributes(plainAttributes, range: NSRange(location: 0, length: text.length))
            textStorage?.setAttributedString(text)
            typingAttributes = plainAttributes
            setSelectedRange(NSRange(location: text.length, length: 0))
            hovered = nil
        }
    }

    /// How high the rows of the view are: one row with no item.
    var rowsHeight: CGFloat {
        guard let manager = layoutManager, let container = textContainer else { return rowHeight }
        manager.ensureLayout(for: container)
        return max(manager.usedRect(for: container).height, rowHeight)
    }

    /// Each line is a row of the panel, with its text where the page
    /// has it.
    func layoutManager(_ layoutManager: NSLayoutManager,
                       shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
                       lineFragmentUsedRect: UnsafeMutablePointer<NSRect>,
                       baselineOffset: UnsafeMutablePointer<CGFloat>,
                       in textContainer: NSTextContainer, forGlyphRange glyphRange: NSRange) -> Bool {
        lineFragmentRect.pointee.size.height = rowHeight
        lineFragmentUsedRect.pointee.size.height = rowHeight
        // On a whole pixel line, as the page has its text.
        let scale = window?.backingScaleFactor ?? 1
        let top = lineFragmentRect.pointee.minY
        baselineOffset.pointee = ((top + baseline) * scale).rounded() / scale - top
        return true
    }

    override func didChangeText() {
        super.didChangeText()
        // A comma ends an item, also in a text that is pasted.
        if !isPlain, !hasMarkedText(), string.contains(where: { $0 == "," || $0.isNewline }) { items = items }
        typingAttributes = plainAttributes
        needsDisplay = true
        owner?.frontValueTyped()
        // The document has a change that is not saved: the owner asks
        // for the text, and gets the value with it (`fetchMarkdown`).
        owner?.contentDidChange?()
    }

    /// The text that is no item yet, with no spaces around it.
    private var hasPlainText: Bool {
        string.contains { !$0.isWhitespace && $0 != "\u{FFFC}" }
    }

    override func insertNewline(_ sender: Any?) {
        // Return makes the item of the text, and with no text it ends.
        if !isPlain, hasPlainText {
            items = items
            owner?.frontValueTyped()
        } else {
            owner?.frontFieldEnded(.return)
        }
    }

    /// True when the caret is in the first line of the text, or in the
    /// last one.
    private func caretIsOnEdgeLine(first: Bool) -> Bool {
        guard let manager = layoutManager, let container = textContainer else { return true }
        manager.ensureLayout(for: container)
        let count = manager.numberOfGlyphs
        guard count > 0 else { return true }
        let character = min(selectedRange().location, (string as NSString).length)
        let glyph = min(manager.glyphIndexForCharacter(at: character), count - 1)
        let line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let edge = manager.lineFragmentRect(forGlyphAt: first ? 0 : count - 1, effectiveRange: nil)
        return line.minY == edge.minY
    }

    override func moveUp(_ sender: Any?) {
        if caretIsOnEdgeLine(first: true) { owner?.frontFieldEnded(.up) } else { super.moveUp(sender) }
    }

    override func moveDown(_ sender: Any?) {
        if caretIsOnEdgeLine(first: false) { owner?.frontFieldEnded(.down) } else { super.moveDown(sender) }
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        !GoMenuKeys.has(menuItem.action) && super.validateMenuItem(menuItem)
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        !GoMenuKeys.has(item.action) && super.validateUserInterfaceItem(item)
    }

    override func insertTab(_ sender: Any?) { owner?.frontFieldEnded(.tab) }
    override func insertBacktab(_ sender: Any?) { owner?.frontFieldEnded(.backtab) }
    // Escape drops the value. Not the Escape of the page, which ends
    // Edit Mode.
    override func cancelOperation(_ sender: Any?) { owner?.frontFieldEnded(.cancel) }
    override func complete(_ sender: Any?) { owner?.frontFieldEnded(.cancel) }

    override func paste(_ sender: Any?) { pasteAsPlainText(sender) }

    /// The items in a range of the text.
    private func items(in range: NSRange) -> [String] {
        guard let storage = textStorage else { return [] }
        var items: [String] = []
        storage.enumerateAttribute(.attachment, in: range) { value, range, _ in
            if let cell = (value as? NSTextAttachment)?.attachmentCell as? FrontTagCell {
                items.append(cell.item)
            } else {
                items += storage.attributedSubstring(from: range).string
                    .components(separatedBy: CharacterSet(charactersIn: ",\n"))
                    .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            }
        }
        return items
    }

    /// The items of the selection go out with their text, as the source
    /// has them: an item is no character of the text.
    override func copy(_ sender: Any?) {
        guard !isPlain, selectedRange().length > 0 else { return super.copy(sender) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(items(in: selectedRange()).joined(separator: ", "), forType: .string)
    }

    // Backspace after an item selects it, and the next one takes it
    // away, as a token field of the system does it.
    override func deleteBackward(_ sender: Any?) {
        if !selectItem(at: selectedRange().location - 1) { super.deleteBackward(sender) }
    }

    override func deleteForward(_ sender: Any?) {
        if !selectItem(at: selectedRange().location) { super.deleteForward(sender) }
    }

    /// Selects the item at a character, when the caret is alone beside
    /// it. False for no item there, or with a selection.
    private func selectItem(at character: Int) -> Bool {
        guard selectedRange().length == 0, let storage = textStorage, character >= 0, character < storage.length,
              storage.attribute(.attachment, at: character, effectiveRange: nil) != nil else { return false }
        setSelectedRange(NSRange(location: character, length: 1))
        return true
    }

    /// True for an item in the selection, which draws as a selected
    /// token.
    fileprivate func isSelected(_ character: Int) -> Bool {
        window?.firstResponder === self && NSLocationInRange(character, selectedRange())
    }

    // The caret is as high as a token, not as high as the row.
    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        let high = min(panel.token_height, rect.height)
        var caret = rect
        if flag {
            caret.origin.y += (rect.height - high) / 2
            caret.size.height = high
            caret = backingAlignedRect(caret, options: .alignAllEdgesNearest)
        }
        super.drawInsertionPoint(in: caret, color: color, turnedOn: flag)
    }

    /// The character of the item below the pointer of an event.
    private func item(at event: NSEvent) -> Int? {
        guard let manager = layoutManager, let container = textContainer, let storage = textStorage else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        let glyph = manager.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: nil)
        guard glyph < manager.numberOfGlyphs,
              manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).contains(point)
        else { return nil }
        let character = manager.characterIndexForGlyph(at: glyph)
        return storage.attribute(.attachment, at: character, effectiveRange: nil) != nil ? character : nil
    }

    // A double click on an item makes it text again, selected, for a
    // reader to change it. A comma or Return makes it an item again.
    override func mouseDown(with event: NSEvent) {
        guard event.clickCount == 2, let character = item(at: event),
              let cell = (textStorage?.attribute(.attachment, at: character, effectiveRange: nil) as? NSTextAttachment)?
                  .attachmentCell as? FrontTagCell
        else { return super.mouseDown(with: event) }
        hovered = nil
        insertText(cell.item, replacementRange: NSRange(location: character, length: 1))
        setSelectedRange(NSRange(location: character, length: (cell.item as NSString).length))
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let over = item(at: event)
        if over != hovered {
            hovered = over
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hovered != nil {
            hovered = nil
            needsDisplay = true
        }
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        givesKeysAway = true
        owner?.frontFieldEnded(nil)
        return true
    }
}

/// The Go menu has the arrow keys with no other key, and takes them
/// before `keyDown` from each view that can scroll, as a text view can.
/// With a caret they are the caret's, in the page and in a value of
/// front matter: an item that is off lets its key through.
private enum GoMenuKeys {
    static func has(_ action: Selector?) -> Bool {
        switch action {
        case #selector(NSResponder.scrollLineUp(_:)), #selector(NSResponder.scrollLineDown(_:)),
             #selector(NSResponder.scrollToBeginningOfDocument(_:)), #selector(NSResponder.scrollToEndOfDocument(_:)):
            return true
        default:
            return false
        }
    }
}

/// The layout of the text of a value of front matter in its field. The
/// text is not made heavier for the screen, as the page draws its text.
/// A selected item of a `FrontTagsView` draws its own selected token, so
/// the background of the selection is only behind the text that is no
/// item.
nonisolated private final class FrontTagsLayoutManager: NSLayoutManager {
    override func showCGGlyphs(_ glyphs: UnsafePointer<CGGlyph>, positions: UnsafePointer<CGPoint>, count glyphCount: Int,
                               font: NSFont, textMatrix: CGAffineTransform,
                               attributes: [NSAttributedString.Key: Any] = [:], in cgContext: CGContext) {
        cgContext.saveGState()
        cgContext.setShouldSmoothFonts(false)
        super.showCGGlyphs(glyphs, positions: positions, count: glyphCount, font: font, textMatrix: textMatrix,
                           attributes: attributes, in: cgContext)
        cgContext.restoreGState()
    }

    override func fillBackgroundRectArray(_ rectArray: UnsafePointer<NSRect>, count rectCount: Int,
                                          forCharacterRange charRange: NSRange, color: NSColor) {
        guard let storage = textStorage, let container = textContainers.first else { return }
        storage.enumerateAttribute(.attachment, in: charRange) { value, range, _ in
            guard value == nil else { return }
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: glyphs, in: container) { rect, _ in
                var rect = rect
                super.fillBackgroundRectArray(&rect, count: 1, forCharacterRange: range, color: color)
            }
        }
    }
}

/// One item in a `FrontTagsView`: its text on its token as the page
/// draws it, and the room to the next item in its width.
private final class FrontTagCell: NSTextAttachmentCell {
    let item: String
    private let line: CTLine
    /// The text on a selected token.
    private let selectedLine: CTLine
    /// The color of the token, and of the token below the pointer.
    private let fill: NSColor
    private let hoverFill: NSColor
    /// The room of the token at each side of the text, its height, and
    /// the radius of its corners.
    private let inset: CGFloat
    private let tokenHeight: CGFloat
    private let radius: CGFloat
    /// How wide the text is, and where the line of the text is in a row.
    private let width: CGFloat
    private let baseline: CGFloat
    /// The room of the cell, and where it is from the line of the text.
    private nonisolated let room: NSSize
    private nonisolated let below: CGFloat

    init(item: String, font: NSFont, text: NSColor, token: NSColor, tokenHover: NSColor, width: CGFloat,
         panel: mdcore_front_panel_place, baseline: CGFloat) {
        let room = NSSize(width: width + 2 * panel.token_inset + panel.token_gap, height: panel.line)
        self.item = item
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: text]
        line = CTLineCreateWithAttributedString(NSAttributedString(string: item, attributes: attributes))
        selectedLine = CTLineCreateWithAttributedString(NSAttributedString(
            string: item, attributes: [.font: font, .foregroundColor: NSColor.alternateSelectedControlTextColor]))
        fill = token
        hoverFill = tokenHover
        inset = panel.token_inset
        tokenHeight = panel.token_height
        radius = panel.token_radius
        self.width = width
        self.baseline = baseline
        self.room = room
        below = baseline - room.height
        super.init(textCell: item)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    nonisolated override func cellSize() -> NSSize { room }

    nonisolated override func cellBaselineOffset() -> NSPoint { NSPoint(x: 0, y: below) }

    // The text view gives a cell a width of whole points from its size:
    // its frame has the parts of a point too.
    nonisolated override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect,
                                        glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        NSRect(x: 0, y: below, width: room.width, height: room.height)
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?,
                       characterIndex charIndex: Int, layoutManager: NSLayoutManager) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let view = controlView as? FrontTagsView
        // From the top of the row of the item, as the page does it.
        let glyph = layoutManager.glyphIndexForCharacter(at: charIndex)
        var top = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
        top += view?.textContainerOrigin.y ?? 0
        let left = cellFrame.minX + (view?.shift ?? 0)
        // The token, at whole pixels, as the page draws it.
        let high = min(tokenHeight, room.height)
        var shape = NSRect(x: left, y: top + (room.height - high) / 2, width: width + 2 * inset, height: high)
        shape = controlView?.backingAlignedRect(shape, options: .alignAllEdgesNearest) ?? shape
        let selected = view?.isSelected(charIndex) == true
        (selected ? NSColor.selectedContentBackgroundColor : view?.hovered == charIndex ? hoverFill : fill).setFill()
        NSBezierPath(roundedRect: shape, xRadius: radius, yRadius: radius).fill()
        // The text as the page draws it: on a whole pixel line, at parts
        // of a pixel along it, and not made heavier for the screen.
        let scale = controlView?.window?.backingScaleFactor ?? 1
        let y = ((top + baseline) * scale).rounded() / scale
        context.saveGState()
        context.setShouldSmoothFonts(false)
        context.setShouldSubpixelPositionFonts(true)
        context.setShouldSubpixelQuantizeFonts(false)
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: left + inset, y: y)
        CTLineDraw(selected ? selectedLine : line, context)
        context.restoreGState()
    }
}

extension NativeRendererView: NSPopoverDelegate {
    /// Opens the popover of the image at a point of the page. False for a
    /// point on no image.
    fileprivate func showImagePopover(at point: NSPoint) -> Bool {
        // The popover of another picture first: a description that was
        // typed in it changes the text, and the ranges after it.
        closeImagePopover()
        guard let image = image(at: point) else { return false }
        editedImage = image

        let file = imageFile(at: image.address)
        let content = NativeImagePopoverController(
            description: image.description,
            // The name of the file as a reader knows it, or the address
            // of an image that is no file here.
            fileName: file?.lastPathComponent ?? image.address,
            // A document with no file has no folder for a picture, and
            // an image with no address of its own takes it from a
            // definition, which this does not change.
            canReplace: imageFileChooser != nil && assetBaseURL != nil && image.hasAddress,
            hasFile: file.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)
        content.descriptionChanged = { [weak self] in self?.setImageDescription($0) }
        content.replaceRequested = { [weak self] in self?.replaceImageFile() }
        content.showInFinderRequested = { [weak self] in
            guard let self, let image = self.editedImage, let file = self.imageFile(at: image.address) else { return }
            NSWorkspace.shared.activateFileViewerSelecting([file])
        }
        content.removeRequested = { [weak self] in self?.removeImage() }

        // The ring is a little outside the picture, on the page: it goes
        // with the page in a scroll.
        let ring = ImageRingView(frame: image.frame.insetBy(dx: -ImageRingView.outset, dy: -ImageRingView.outset))
        page.addSubview(ring)
        imageRing = ring

        let popover = NSPopover()
        popover.contentViewController = content
        // A click outside closes it, as a click on another picture does.
        popover.behavior = .transient
        popover.delegate = self
        popover.show(relativeTo: image.frame, of: page, preferredEdge: .maxY)
        imagePopover = popover
        return true
    }

    /// Takes the popover and the ring away. The image that was changed
    /// stays, for a change that goes on with no popover (a file chooser).
    private func hideImagePopover() {
        let popover = imagePopover
        // First: the popover that closes is none of the view's any more.
        imagePopover = nil
        popover?.close()
        imageRing?.removeFromSuperview()
        imageRing = nil
    }

    fileprivate func closeImagePopover() {
        // A description that the reader typed and did not end with Return.
        (imagePopover?.contentViewController as? NativeImagePopoverController)?.commitDescription()
        hideImagePopover()
        editedImage = nil
    }

    /// The document is another one, or changed outside the popover: the
    /// range of the image is of the text before. The popover goes, and a
    /// description that was typed in it goes with it.
    fileprivate func discardImagePopover() {
        guard editedImage != nil || imagePopover != nil else { return }
        (imagePopover?.contentViewController as? NativeImagePopoverController)?.discardDescription()
        editedImage = nil
        hideImagePopover()
    }

    /// After a new layout: the picture can be at another place of the
    /// page (a picture above it got its size, the window another width).
    /// The ring and the popover go there, or go away when the picture is
    /// not found where it was.
    fileprivate func followEditedImage() {
        guard let popover = imagePopover, let ring = imageRing, let edited = editedImage else { return }
        let inner = ring.frame.insetBy(dx: ImageRingView.outset, dy: ImageRingView.outset)
        guard let now = image(at: NSPoint(x: inner.midX, y: inner.midY)), now.start == edited.start else {
            // Not at the old place: one more look where the layout has it
            // is a call that the core does not have; the popover closes.
            closeImagePopover()
            return
        }
        guard now.frame != inner else { return }
        ring.frame = now.frame.insetBy(dx: -ImageRingView.outset, dy: -ImageRingView.outset)
        popover.positioningRect = now.frame
    }

    public func popoverWillClose(_ notification: Notification) {
        guard (notification.object as? NSPopover) === imagePopover else { return }
        // The reader closed it (a click outside, Escape): what the field
        // has goes to the document.
        (imagePopover?.contentViewController as? NativeImagePopoverController)?.commitDescription()
    }

    public func popoverDidClose(_ notification: Notification) {
        let closed = notification.object as? NSPopover
        if closed === languagePopover {
            // The pill goes with the pointer again.
            languagePopover = nil
            updatePointerShape()
            return
        }
        guard closed === imagePopover else { return }
        hideImagePopover()
        editedImage = nil
    }

    /// After the core changed text away from the caret, for a control
    /// of the host on the page (the image of the popover, the language
    /// of a code block): the caret is where it was, and the
    /// view stays where it is.
    private func didEditAwayFromCaret() {
        didEdit(awayFromCaret: true)
        setNeedsDraw()
        updatePageArea()
    }

    /// Gives the image another description, another address, or the two.
    /// The core writes the Markdown. With no image at its place any more
    /// (the text changed under the popover), nothing changes.
    private func setImage(description: String? = nil, address: String? = nil) {
        guard let image = editedImage else { return }
        // One step of Undo, of its own.
        if mdcore_set_image(ctx, image.start, description, description?.utf8.count ?? -1,
                            address, address?.utf8.count ?? -1) {
            didEditAwayFromCaret()
        }
    }

    private func setImageDescription(_ description: String) {
        setImage(description: description)
    }

    private func removeImage() {
        // Not the description of the field: the image goes.
        (imagePopover?.contentViewController as? NativeImagePopoverController)?.discardDescription()
        if let image = editedImage {
            if mdcore_remove_image(ctx, image.start) { didEditAwayFromCaret() }
        }
        closeImagePopover()
    }

    /// The reader chooses another file: the owner saves a copy beside the
    /// document and gives its address, which goes into the image.
    private func replaceImageFile() {
        guard editedImage != nil, let chooser = imageFileChooser else { return }
        // The sheet of the file chooser takes the keys: the popover goes.
        // The image stays the one that is changed.
        hideImagePopover()
        chooser { [weak self] path in
            guard let self else { return }
            defer { self.editedImage = nil }
            guard let path else { return }
            self.setImage(address: path)
        }
    }
}

extension NativeRendererView: DocumentEditor {
    func fetchMarkdown(_ completion: @escaping (String?) -> Void) {
        // A value of front matter that the reader typed and did not end
        // with Return is in the text that is saved, and so is the key of
        // a new entry.
        commitFrontValue()
        completion(sourceTextWithFrontKey())
    }

    func load(markdown: String, assetBaseURL: URL?) {
        self.assetBaseURL = assetBaseURL
        open(markdown, keepsScroll: true)
        // The text at the caret can have other styles in the new text.
        noteFormatting()
    }

    /// The core has the headings after each change, with no parse.
    func currentOutline() -> [TOCItem]? {
        MarkdownTOC.buildTree(outlineHeadings())
    }

    /// The headings of the core in order (`mdcore_outline`).
    func outlineHeadings() -> [MarkdownTOC.RawHeading] {
        Self.outlineHeadings(of: ctx)
    }

    /// The headings of the outline of a context of the core.
    static func outlineHeadings(of ctx: UnsafeMutableRawPointer?) -> [MarkdownTOC.RawHeading] {
        var count = 0
        var titles: UnsafePointer<UInt8>?
        guard let headings = mdcore_outline(ctx, &count, &titles) else { return [] }
        return UnsafeBufferPointer(start: headings, count: count).map { heading in
            let title = titles.map {
                String(decoding: UnsafeBufferPointer(start: $0 + heading.title_start, count: heading.title_end - heading.title_start), as: UTF8.self)
            } ?? ""
            return MarkdownTOC.RawHeading(level: heading.level, title: title, sourceLine: heading.line)
        }
    }
}

extension NativeRendererView: FormattingEditor {
    /// All the controls of the bar.
    var formattingControls: FormattingControls {
        [.heading, .emphasis, .link, .lists, .styling, .sourceMode]
    }

    /// The styles of the core by the names of the commands of the bar.
    private static let formats: [String: mdcore_format] = [
        "bold": MDCORE_FORMAT_BOLD,
        "italic": MDCORE_FORMAT_ITALIC,
        "strikethrough": MDCORE_FORMAT_STRIKE,
        "code": MDCORE_FORMAT_CODE,
    ]

    /// The names of the lists in the popover of the bar, in the order
    /// of `mdcore_list`. The command of a list is its name and "List".
    private static let listStyles = ["none", "bullet", "ordered", "task"]

    /// The styles of a block of the core by their names in the popover
    /// of the bar.
    private static let blockStyles: [String: mdcore_block] = [
        "none": MDCORE_BLOCK_NONE,
        "quote": MDCORE_BLOCK_QUOTE,
        "code": MDCORE_BLOCK_CODE,
        "plain": MDCORE_BLOCK_PLAIN,
        "fenced": MDCORE_BLOCK_FENCED,
        "table": MDCORE_BLOCK_TABLE,
    ]

    /// What a command of the bar or of the Format menu is for the core.
    private enum FormatCommand {
        case style(mdcore_format)
        /// 0: body text.
        case heading(Int32)
        /// On for blocks in no such list, off for an item of it.
        case list(Int32)
        case quote
        /// The popover of the bar makes the link (`insertLink`).
        case link
    }

    /// The command of a name ("bold", "h0" to "h6"), nil for one that
    /// the core does not have.
    private static func formatCommand(_ name: String) -> FormatCommand? {
        if let format = formats[name] { return .style(format) }
        if name.hasSuffix("List"), let list = listStyles.firstIndex(of: String(name.dropLast(4))), list > 0 {
            return .list(Int32(list))
        }
        if name == "quote" { return .quote }
        if name == "link" { return .link }
        guard name.count == 2, name.first == "h", let level = Int32(name.dropFirst()),
              (0...6).contains(level) else { return nil }
        return .heading(level)
    }

    func canExec(_ command: String) -> Bool {
        Self.formatCommand(command) != nil
    }

    func exec(_ command: String) {
        // The text of an input method that is not final is no text of
        // the document yet: the command is for the text that is there.
        guard let command = Self.formatCommand(command) else { return }
        format {
            switch command {
            case .style(let format): mdcore_format_toggle(ctx, Int32(format.rawValue))
            case .heading(let level): mdcore_format_heading(ctx, level)
            case .list(let list): mdcore_format_list(ctx, list, true)
            case .quote: mdcore_format_quote(ctx)
            case .link: false
            }
        }
    }

    /// Runs a command of the core for the text at the caret, and tells
    /// the session of the change. With no change, the bar gets what
    /// the text has: a control of it can show the command as done
    /// before it runs (the title of the text style).
    private func format(_ command: () -> Bool) {
        if isEditable && hasCaret && markedText == nil && command() {
            didEdit()
        } else {
            formattingControlClosed()
        }
    }

    func fetchListStyle(_ completion: @escaping (String) -> Void) {
        completion(Self.listStyles[Int(formattingState.list)])
    }

    var linkUsesPopover: Bool { true }

    func formattingControlClosed() {
        shownFormatting = nil
        noteFormatting()
    }

    func fetchLinkSelection(expandingLink: Bool, _ completion: @escaping (EditorLinkSelection?) -> Void) {
        guard isEditable, hasCaret, markedText == nil else {
            completion(nil)
            return
        }
        var to = 0, length = 0
        // The text can be nil for an empty one: the range says if
        // there is a place for a link.
        var from = -1
        let text = mdcore_link_selection(ctx, expandingLink, &from, &to, &length)
        guard from >= 0 else {
            completion(nil)
            return
        }
        let label = String(decoding: UnsafeRawBufferPointer(start: text, count: text == nil ? 0 : length), as: UTF8.self)
        completion(.init(text: label, from: from, to: to))
    }

    func insertLink(text: String, url: String, from: Int, to: Int) {
        let text = Array(text.utf8), url = Array(url.utf8)
        format {
            text.withUnsafeBufferPointer { text in
                url.withUnsafeBufferPointer { url in
                    mdcore_format_link(ctx, text.baseAddress, text.count, url.baseAddress, url.count, from, to)
                }
            }
        }
    }

    func setListStyle(_ style: String) {
        guard isEditable, hasCaret, markedText == nil, let list = Self.listStyles.firstIndex(of: style) else { return }
        if mdcore_format_list(ctx, Int32(list), false) { didEdit() }
    }

    func fetchHeadingLevel(_ completion: @escaping (Int) -> Void) {
        completion(Int(formattingState.heading))
    }

    func fetchBlockStyle(_ completion: @escaping (String) -> Void) {
        let block = formattingState.block
        completion(Self.blockStyles.first { Int32($0.value.rawValue) == block }?.key ?? "none")
    }

    func setBlockStyle(_ style: String, language: String) {
        guard let block = Self.blockStyles[style] else { return }
        if block == MDCORE_BLOCK_TABLE {
            let first = Array(MarkdownTableSource.newTableHeading(1).utf8)
            let second = Array(MarkdownTableSource.newTableHeading(2).utf8)
            format {
                first.withUnsafeBufferPointer { first in
                    second.withUnsafeBufferPointer { second in
                        mdcore_insert_table(ctx, first.baseAddress, first.count, second.baseAddress, second.count)
                    }
                }
            }
            return
        }
        let language = Array(language.utf8)
        format {
            language.withUnsafeBufferPointer {
                mdcore_format_block(ctx, Int32(block.rawValue), $0.baseAddress, $0.count)
            }
        }
    }

    /// The styles of the text at the caret, the level of its heading,
    /// its list, and its quote.
    private var formattingState: mdcore_formatting {
        var state = mdcore_formatting()
        mdcore_format_state(ctx, &state)
        return state
    }

    /// Tells the bar the styles of the text at the caret, when they are
    /// other ones than it has: after each change of the caret, of the
    /// selection, or of the text, and not with each step of a scroll.
    fileprivate func noteFormatting() {
        guard isEditable, let formattingDidChange else {
            shownFormatting = nil
            return
        }
        let state = formattingState
        guard state != shownFormatting else { return }
        shownFormatting = state
        var commands = Set(Self.formats.filter { state.formats & (1 << $0.value.rawValue) != 0 }.map(\.key))
        if state.list > 0 { commands.insert(Self.listStyles[Int(state.list)] + "List") }
        if state.quote { commands.insert("quote") }
        if state.link { commands.insert("link") }
        formattingDidChange(Int(state.heading), commands, nil)
    }
}

/// What the bar shows of the text at the caret (`noteFormatting`).
extension mdcore_formatting: @retroactive Equatable {
    public static func == (a: mdcore_formatting, b: mdcore_formatting) -> Bool {
        a.formats == b.formats && a.heading == b.heading && a.list == b.list && a.quote == b.quote && a.link == b.link
    }
}

extension NativeRendererView: @preconcurrency NSTextInputClient {
    /// After a change of the text by the reader.
    /// `awayFromCaret`: by a control of the host on the page
    /// (`didEditAwayFromCaret`), not at the caret.
    fileprivate func didEdit(awayFromCaret: Bool = false) {
        // A change from outside the popover of an image (a key, Undo): the
        // image is at another place of the text, or is none.
        if !awayFromCaret { discardImagePopover() }
        // The pills of a diagram hold its block number, which an edit can
        // give another block (as a new text in `open`).
        hidePills()
        figureDrag = nil
        columnDrag = nil
        releaseFigurePinch()
        noteFindCount()
        // `open` compares with the text that it showed; that is another
        // one now.
        shownMarkdown = nil
        // Another change than the field's own (a task that was set by a
        // click) is the newest step of Undo now: Escape in the field of
        // a value takes back none (`commitFrontValue` counts its own
        // after this).
        frontField?.commits = 0
        let caretFrame = caretIndicator.frame
        if awayFromCaret {
            // The caret is where it was, which can be far from the text
            // that changed: the view stays where it is.
            updatePageArea()
            noteFormatting()
            setNeedsDraw(soon: true)
        } else {
            caretDidMove()
        }
        // The caret starts its blink again with each change of the text,
        // also with one that leaves it where it was (a delete of the
        // text after it).
        if caretIndicator.frame == caretFrame, caretIndicator.displayMode == .automatic {
            caretIndicator.displayMode = .automatic
        }
        contentDidChange?()
    }

    /// After the caret got another place: the view shows it there.
    private func caretDidMove() {
        // A move to a part of the page that had no layout gave it one.
        // The caret's own view gets its place with the page area.
        updatePageArea()
        keepCaretInView()
        noteFormatting()
        setNeedsDraw(soon: true)
    }

    /// Puts the system's caret where the core's caret is, and shows it
    /// while the view takes the keys.
    fileprivate func updateCaretIndicator() {
        // Each change of the selection comes here (a drag too).
        sourceAccess?.noteChanges()
        var x = 0.0, y = 0.0, height = 0.0
        let hasKeys = window?.firstResponder === self && window?.isKeyWindow == true
        let takesKeys = isEditable && hasCaret && hasKeys
        // The marks of the source at the caret show only while the view
        // takes the keys; the text of a block changes with that.
        // The popover of a language has the keys for the page: the code
        // of a formula or a diagram shows only at the caret of a page
        // with the keys, and with no code the block has no pill for its
        // popover.
        let coreKeys = hasKeys || languagePopover != nil
        if coreKeys != coreHasKeys {
            coreHasKeys = coreKeys
            mdcore_set_focused(ctx, coreKeys)
            setNeedsDraw()
        }
        // With text selected, the selection shows where the keys go.
        // A change of the system's caret starts its blink again and
        // makes a display pass, so only what is another value is set:
        // this runs after each key and each step of a scroll.
        // Not in the part of a code block that scrolled out of its card.
        guard takesKeys, !mdcore_has_selection(ctx), mdcore_caret_rect(ctx, &x, &y, &height), !mdcore_caret_hidden(ctx) else {
            if caretIndicator.displayMode != .hidden { caretIndicator.displayMode = .hidden }
            return
        }
        // The page is in the space of the core's page.
        let frame = NSRect(x: x - 1, y: y, width: 2, height: height)
        if caretIndicator.frame != frame { caretIndicator.frame = frame }
        if caretIndicator.displayMode != .automatic { caretIndicator.displayMode = .automatic }
    }

    override func becomeFirstResponder() -> Bool {
        defer { updateCaretIndicator() }
        // Writing Tools asks the first responder; made here, not at the
        // first frame.
        if #available(macOS 15.2, *), writingToolsCoordinator == nil, NSWritingToolsCoordinator.isWritingToolsAvailable {
            // Its results in the system's panel
            // (`NativeRendererView: NSWritingToolsCoordinator.Delegate`).
            let coordinator = NSWritingToolsCoordinator(delegate: self)
            coordinator.preferredBehavior = .limited
            coordinator.preferredResultOptions = .plainText
            writingToolsCoordinator = coordinator
        }
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        defer {
            // The view is still first responder inside the call.
            DispatchQueue.main.async { [weak self] in self?.updateCaretIndicator() }
        }
        return super.resignFirstResponder()
    }

    /// Text from the system's text input, which gives a string or an
    /// attributed string.
    private func plainText(_ string: Any) -> String {
        (string as? String) ?? (string as? NSAttributedString)?.string ?? ""
    }

    /// Puts text in at the caret, or in the place of the text of an input
    /// method that is not final. Returns where the text starts in the
    /// source, how many bytes the core has before it for it, and if the
    /// core made the edit (the start alone does not say it: the core can
    /// move the caret after the text).
    /// `typed`: text of a key or of an input method, which goes on in
    /// one step of Undo with the text typed before it; a paste is a step
    /// of its own.
    @discardableResult
    private func put(_ text: String, typed: Bool = true, composing: Bool = false) -> (start: Int, lead: Int, applied: Bool) {
        var text = text
        let marked = markedText
        var start = marked?.start ?? mdcore_caret_offset(ctx)
        let end = start + (marked?.length ?? 0)
        markedText = nil
        guard hasCaret, start >= 0 else { return (start, 0, false) }
        // With all of the text of the input method taken back, what the
        // core put before it goes too.
        if text.isEmpty { start -= marked?.lead ?? 0 }
        var applied = true
        text.withUTF8 { utf8 in
            utf8.withMemoryRebound(to: CChar.self) {
                // One change of the source, also for a text that takes
                // the place of another one: of the text of the input
                // method, or of the text that is selected.
                if marked != nil {
                    // A paste in the place of the text of an input method
                    // is a step of its own, not a new form of that text.
                    if !typed { mdcore_end_undo_group(ctx) }
                    mdcore_replace_text(ctx, start, end, $0.baseAddress, $0.count)
                } else if $0.count > 0, composing {
                    // The first form of the text of an input method goes
                    // in as it is: a quote mark of a dead key gets no
                    // pair, because the next form takes its place.
                    applied = mdcore_insert_marked(ctx, $0.baseAddress, $0.count)
                } else if $0.count > 0, typed {
                    applied = mdcore_insert(ctx, $0.baseAddress, $0.count)
                } else if $0.count > 0 {
                    applied = mdcore_paste(ctx, $0.baseAddress, $0.count)
                }
            }
        }
        // The core put nothing in (a selection that it has no edit for):
        // no text of an input method is in the document.
        guard applied else { return (-1, 0, false) }
        // The text ends at the caret. Where the core put bytes before
        // it, it starts later than `start`.
        let placed = mdcore_caret_offset(ctx) - text.utf8.count
        return (placed, marked?.lead ?? max(placed - start, 0), true)
    }

    /// Scrolls so that the line of the caret shows, with a little room.
    private func keepCaretInView() {
        var x = 0.0, y = 0.0, height = 0.0
        guard mdcore_caret_rect(ctx, &x, &y, &height) else { return }
        // Not against a scroll that a key started.
        endScrollAnimation()
        let room = Self.caretRoom
        let top = visiblePageRange.lowerBound, bottom = visiblePageRange.upperBound
        if y - room < top {
            scroll(toY: y - room - scrollView.contentInsets.top)
        } else if y + height + room > bottom {
            scroll(toY: y + height + room - scrollView.contentView.bounds.height)
        }
    }

    /// The text that is not final with a part of it changed: an input
    /// method can give a new form of a part of its text only. The range
    /// counts from the start of the text that is not final, in UTF-16
    /// units. With no such range, the new text is all of it.
    private func replacingMarked(_ replacementRange: NSRange, with text: String) -> String {
        guard let marked = markedText?.text, replacementRange.location != NSNotFound,
              let range = Range(replacementRange, in: marked) else { return text }
        return marked.replacingCharacters(in: range, with: text)
    }

    func insertText(_ string: Any, replacementRange: NSRange) {
        finishLoading()
        put(replacingMarked(replacementRange, with: plainText(string)))
        didEdit()
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        finishLoading()
        // The text of an input method while the reader makes it: it is in
        // the document as it is typed, and each new form takes the place
        // of the one before. It has no line under it yet.
        let text = replacingMarked(replacementRange, with: plainText(string))
        // The selection that the input method has in its text counts
        // from the start of the new part.
        var selection = selectedRange
        if markedText != nil, replacementRange.location != NSNotFound {
            selection.location += replacementRange.location
        }
        let units = text.utf16.count
        selection.location = min(max(selection.location, 0), units)
        selection.length = min(max(selection.length, 0), units - selection.location)
        let (start, lead, _) = put(text, composing: true)
        markedText = text.isEmpty || start < 0 ? nil : (start, text.utf8.count, text, selection, lead)
        didEdit()
    }

    func unmarkText() {
        markedText = nil
    }

    // The view gives the system's text input the text that is not final
    // as the only text there is: it starts at 0. The selection in it is
    // the one that the input method gave; the view's own caret shows at
    // the end of that text.

    func selectedRange() -> NSRange {
        markedText?.selection ?? NSRange(location: 0, length: 0)
    }

    func markedRange() -> NSRange {
        markedText.map { NSRange(location: 0, length: $0.text.utf16.count) } ?? NSRange(location: NSNotFound, length: 0)
    }

    func hasMarkedText() -> Bool {
        markedText != nil
    }

    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
        nil
    }

    func validAttributesForMarkedText() -> [NSAttributedString.Key] {
        []
    }

    /// Where the window of an input method goes: at the caret.
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        var x = 0.0, y = 0.0, height = 0.0
        guard let window, mdcore_caret_rect(ctx, &x, &y, &height) else { return .zero }
        // The caret is in the space of the page; the page is the document
        // view of the scroll view.
        let inView = convert(NSRect(x: x, y: y, width: 1, height: height), from: page)
        return window.convertToScreen(convert(inView, to: nil))
    }

    func characterIndex(for point: NSPoint) -> Int {
        NSNotFound
    }

    /// The commands of the system's key bindings that move the caret,
    /// with the move of the core for each and if it selects.
    private static let caretMoves: [Selector: (move: mdcore_move, extend: Bool)] = {
        typealias R = NSResponder
        let moves: [(Selector, Selector, mdcore_move)] = [
            (#selector(R.moveLeft(_:)), #selector(R.moveLeftAndModifySelection(_:)), MDCORE_MOVE_LEFT),
            (#selector(R.moveBackward(_:)), #selector(R.moveBackwardAndModifySelection(_:)), MDCORE_MOVE_LEFT),
            (#selector(R.moveRight(_:)), #selector(R.moveRightAndModifySelection(_:)), MDCORE_MOVE_RIGHT),
            (#selector(R.moveForward(_:)), #selector(R.moveForwardAndModifySelection(_:)), MDCORE_MOVE_RIGHT),
            (#selector(R.moveWordLeft(_:)), #selector(R.moveWordLeftAndModifySelection(_:)), MDCORE_MOVE_WORD_LEFT),
            (#selector(R.moveWordBackward(_:)), #selector(R.moveWordBackwardAndModifySelection(_:)), MDCORE_MOVE_WORD_LEFT),
            (#selector(R.moveWordRight(_:)), #selector(R.moveWordRightAndModifySelection(_:)), MDCORE_MOVE_WORD_RIGHT),
            (#selector(R.moveWordForward(_:)), #selector(R.moveWordForwardAndModifySelection(_:)), MDCORE_MOVE_WORD_RIGHT),
            (#selector(R.moveUp(_:)), #selector(R.moveUpAndModifySelection(_:)), MDCORE_MOVE_UP),
            (#selector(R.moveDown(_:)), #selector(R.moveDownAndModifySelection(_:)), MDCORE_MOVE_DOWN),
            (#selector(R.moveToLeftEndOfLine(_:)), #selector(R.moveToLeftEndOfLineAndModifySelection(_:)), MDCORE_MOVE_LINE_START),
            (#selector(R.moveToBeginningOfLine(_:)), #selector(R.moveToBeginningOfLineAndModifySelection(_:)), MDCORE_MOVE_LINE_START),
            (#selector(R.moveToRightEndOfLine(_:)), #selector(R.moveToRightEndOfLineAndModifySelection(_:)), MDCORE_MOVE_LINE_END),
            (#selector(R.moveToEndOfLine(_:)), #selector(R.moveToEndOfLineAndModifySelection(_:)), MDCORE_MOVE_LINE_END),
            (#selector(R.moveToBeginningOfParagraph(_:)), #selector(R.moveToBeginningOfParagraphAndModifySelection(_:)), MDCORE_MOVE_PARAGRAPH_START),
            (#selector(R.moveToEndOfParagraph(_:)), #selector(R.moveToEndOfParagraphAndModifySelection(_:)), MDCORE_MOVE_PARAGRAPH_END),
            (#selector(R.moveToBeginningOfDocument(_:)), #selector(R.moveToBeginningOfDocumentAndModifySelection(_:)), MDCORE_MOVE_DOCUMENT_START),
            (#selector(R.moveToEndOfDocument(_:)), #selector(R.moveToEndOfDocumentAndModifySelection(_:)), MDCORE_MOVE_DOCUMENT_END),
        ]
        var table: [Selector: (move: mdcore_move, extend: Bool)] = [:]
        for (plain, selecting, move) in moves {
            table[plain] = (move, false)
            table[selecting] = (move, true)
        }
        // With Option and Shift, up and down select to the two ends of
        // the paragraph.
        table[#selector(R.moveParagraphBackwardAndModifySelection(_:))] = (MDCORE_MOVE_PARAGRAPH_START, true)
        table[#selector(R.moveParagraphForwardAndModifySelection(_:))] = (MDCORE_MOVE_PARAGRAPH_END, true)
        return table
    }()

    /// The commands of the system's key bindings that take text out,
    /// with the move of the core that says how much.
    private static let deleteMoves: [Selector: mdcore_move] = {
        typealias R = NSResponder
        return [
            #selector(R.deleteBackward(_:)): MDCORE_MOVE_LEFT,
            #selector(R.deleteBackwardByDecomposingPreviousCharacter(_:)): MDCORE_MOVE_LEFT,
            #selector(R.deleteForward(_:)): MDCORE_MOVE_RIGHT,
            #selector(R.deleteWordBackward(_:)): MDCORE_MOVE_WORD_LEFT,
            #selector(R.deleteWordForward(_:)): MDCORE_MOVE_WORD_RIGHT,
            #selector(R.deleteToBeginningOfLine(_:)): MDCORE_MOVE_LINE_START,
            #selector(R.deleteToEndOfLine(_:)): MDCORE_MOVE_LINE_END,
            #selector(R.deleteToBeginningOfParagraph(_:)): MDCORE_MOVE_PARAGRAPH_START,
            #selector(R.deleteToEndOfParagraph(_:)): MDCORE_MOVE_PARAGRAPH_END,
        ]
    }()

    /// The text that Control-K took out last, for Control-Y. One for the
    /// app, as the system's text views have it.
    private static var killed = ""

    override func doCommand(by selector: Selector) {
        finishLoading()
        if isEditable, hasCaret, let move = Self.caretMoves[selector] {
            moveCaret(move.move, extend: move.extend)
            return
        }
        if isEditable, hasCaret, let move = Self.deleteMoves[selector] {
            delete(to: move, keepsText: selector == #selector(NSResponder.deleteToEndOfParagraph(_:)))
            return
        }
        // The other commands that the view has (delete, a new line, the
        // scroll keys). Each one that it does not have does nothing.
        if responds(to: selector) {
            perform(selector, with: nil)
        }
    }

    /// Moves the caret as a key says, and keeps it in view.
    private func moveCaret(_ move: mdcore_move, extend: Bool) {
        let moved = mdcore_caret_move(ctx, move, extend)
        if move == MDCORE_MOVE_UP, !extend, mdcore_caret_off_edge(ctx), mdcore_front_value_count(ctx) > 0 {
            // Up in the first line of the text: the last value of the
            // front matter is above it.
            if moved { caretDidMove() }
            editFrontValue(mdcore_front_value_count(ctx) - 1)
            return
        }
        if moved {
            caretDidMove()
        } else if move == MDCORE_MOVE_DOWN, !extend, mdcore_paragraph_below(ctx) {
            // Down from code or a table that ends the document: the core
            // made an empty paragraph after it, the only place below it.
            didEdit()
        }
    }

    /// The UTF-8 text that a core call gives; nil when it is empty.
    private func coreText(_ call: (UnsafeMutableRawPointer?, UnsafeMutablePointer<Int>?) -> UnsafePointer<CChar>?) -> String? {
        var length = 0
        guard let bytes = call(ctx, &length), length > 0 else { return nil }
        return String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self)
    }

    /// The text that is selected, as the page shows it.
    private var selectedText: String? { coreText(mdcore_selection_text) }

    /// The Markdown source of the text that is selected, for Edit Mode.
    private var selectedSource: String? { coreText(mdcore_selection_source) }

    /// What a copy in Read mode gives, as the web reader copies.
    private var readerCopy: String? { coreText(mdcore_selection_reader_copy) }

    /// The source between the two ends of the selection (Edit Mode), and
    /// the offset where it starts: what a tool gets and gives back.
    fileprivate var selectionPart: (text: String, start: Int)? {
        var from = 0, to = 0
        guard let text = coreText({ mdcore_selection_part($0, &from, &to, $1) }) else { return nil }
        return (text, from)
    }

    /// The bytes of the source that the last delete took out.
    private var deletedText: String? { coreText(mdcore_deleted_text) }

    /// Takes out the text that is selected, or the text from the caret
    /// to where a move goes. `keepsText`: for Control-Y.
    private func delete(to move: mdcore_move, keepsText: Bool = false) {
        markedText = nil
        if mdcore_delete(ctx, move) {
            if keepsText {
                // For Control-Y: the bytes of the source that went, from
                // the core, which knows the marks that stayed.
                if let text = deletedText { Self.killed = text }
            }
            didEdit()
        } else {
            // A selection that the core takes no text out for stays.
            caretDidMove()
        }
    }

    private func deleteLines() {
        markedText = nil
        if mdcore_delete_lines(ctx) { didEdit() }
    }

    /// Takes out the selection and puts the Markdown source that went on
    /// the pasteboard: a paste of it at the caret gives the text back.
    @objc func cut(_ sender: Any?) {
        finishLoading()
        guard isEditable, hasCaret, mdcore_has_selection(ctx) else { return }
        markedText = nil
        // The text goes to the pasteboard only when it went out of the
        // document: the core has no edit for some selections.
        guard mdcore_delete(ctx, MDCORE_MOVE_LEFT) else { return }
        if let text = deletedText { putOnPasteboard(text) }
        didEdit()
    }

    override func yank(_ sender: Any?) {
        finishLoading()
        guard isEditable, hasCaret, !Self.killed.isEmpty else { return }
        markedText = nil
        put(Self.killed, typed: false)
        didEdit()
    }

    override func transpose(_ sender: Any?) {
        finishLoading()
        guard isEditable, hasCaret else { return }
        markedText = nil
        if mdcore_transpose(ctx) { didEdit() }
    }

    override func insertNewline(_ sender: Any?) {
        finishLoading()
        guard isEditable, hasCaret else { return }
        // What Return is depends on the block of the caret (a new
        // paragraph, a new list item, a new line of code): the core
        // knows it.
        markedText = nil
        mdcore_insert_break(ctx)
        didEdit()
    }

    /// Tab in Edit Mode: a list item one level deeper, or a tab character
    /// in code and text, as the web editor has it. The core says which
    /// (`mdcore_indent`); a Tab that changes nothing does nothing.
    override func insertTab(_ sender: Any?) {
        finishLoading()
        guard isEditable, hasCaret else { return super.insertTab(sender) }
        indent(outdent: false)
    }

    /// Shift-Tab in Edit Mode: one level less at the start of each line.
    override func insertBacktab(_ sender: Any?) {
        finishLoading()
        guard isEditable, hasCaret else { return super.insertBacktab(sender) }
        indent(outdent: true)
    }

    private func indent(outdent: Bool) {
        markedText = nil
        if mdcore_indent(ctx, outdent) { didEdit() }
    }

    override func cancelOperation(_ sender: Any?) {
        if isEditable { cancelRequested?() }
    }

    @objc func paste(_ sender: Any?) {
        finishLoading()
        // The core can have no edit for the selection (one over two cells
        // of a table): the document did not change.
        guard isEditable, hasCaret else { return }
        let pasteboard = NSPasteboard.general
        // A pasteboard with a picture gives the picture, also when it has
        // text too (a picture that a browser copied has its address): the
        // rule of the web editor.
        if putImage(from: pasteboard) { return }
        guard let text = pasteboard.string(forType: .string), put(text, typed: false).applied else { return }
        didEdit()
    }

    /// The picture of a pasteboard goes in at the caret. False for a
    /// pasteboard with no picture, and with no owner that saves one.
    private func putImage(from pasteboard: NSPasteboard) -> Bool {
        guard let saver = pastedImageSaver, NSImage.canInit(with: pasteboard) else { return false }
        saver(pasteboard) { [weak self] images in
            // The save can end after a sheet: the document can be out of
            // Edit Mode by then. More than one image: each in a
            // paragraph of its own.
            guard let self, self.isEditable, self.hasCaret,
                  self.put(images.joined(separator: "\n\n"), typed: false).applied else {
                // No edit for this selection.
                NSSound.beep()
                return false
            }
            self.didEdit()
            return true
        }
        return true
    }

    /// A drag comes over the page: the page takes it in Edit Mode when it
    /// has a picture. The pasteboard of a drag does not change, so it is
    /// read one time.
    fileprivate func imageDragEntered(_ drag: NSDraggingInfo) {
        dragHasImage = isEditable && pastedImageSaver != nil && NSImage.canInit(with: drag.draggingPasteboard)
    }

    fileprivate func imageDragEnded() {
        dragHasImage = false
    }

    /// The caret goes with the pointer of a drag of a picture, and shows
    /// where the picture goes in. No operation for another drag, and at
    /// a place with no room for text.
    fileprivate func imageDrag(movedTo point: NSPoint) -> NSDragOperation {
        // Edit Mode can end while the drag is over the page.
        guard dragHasImage, isEditable, takeCaret(at: point) else { return [] }
        caretDidMove()
        return .copy
    }

    /// The picture of a drag goes in at the point where it is let go. The
    /// caret of the last move can be at another text by now: that move
    /// can scroll the page to keep the caret in view, under a pointer
    /// that stays.
    fileprivate func dropImage(_ drag: NSDraggingInfo, at point: NSPoint) -> Bool {
        finishLoading()
        guard dragHasImage, isEditable, takeCaret(at: point) else { return false }
        // The keys go on at the picture.
        window?.makeFirstResponder(self)
        return putImage(from: drag.draggingPasteboard)
    }

    // The core keeps the changes of the reader (`mdcore_undo`): the
    // view's own Undo and Redo, before the window's undo manager.

    @objc func undo(_ sender: Any?) {
        stepHistory(redo: false)
    }

    @objc func redo(_ sender: Any?) {
        stepHistory(redo: true)
    }

    private func stepHistory(redo: Bool) {
        finishLoading()
        guard isEditable else { return }
        // The text of an input method that is not final is a part of the
        // last change: the input method lets it go first, while the view
        // still knows its range (an input method can answer with the
        // text as final, which then takes the place of that range).
        if markedText != nil {
            inputContext?.discardMarkedText()
            markedText = nil
        }
        if redo ? mdcore_redo(ctx) : mdcore_undo(ctx) { didEdit() }
    }
}

// MARK: - Diagrams: zoom, move, and their controls

/// The diagrams of the native page do what the ones of the web page do
/// (`mermaidWiringFunction` in `MarkdownHTML+Mermaid.swift`): on hover,
/// the pills of the web reader on macOS 26 (`BlockGlassHUD`, the same
/// view; on macOS 15 with a material of the system for the glass) with Zoom Out, the zoom (a click goes back to 100 %), Zoom In,
/// Copy (the text of the diagram), and Open in Window; Command or Control
/// with the wheel, and a pinch, zoom at the pointer; in Read mode a drag
/// moves the drawing and a double click zooms in two times there (or
/// back to 100 %). The core keeps the zoom of each diagram and draws it
/// again at each zoom (`mdcore_figure_zoom`).
extension NativeRendererView {
    nonisolated static func giveAlertTitles(to ctx: UnsafeMutableRawPointer?) {
        let alertTitles = EscapingHTMLFormatter.calloutTitles
        let titleStorage = alertTitles.flatMap { [strdup($0.key), strdup($0.value)] }
        let pairs = titleStorage.map { $0.map { UnsafePointer<CChar>($0) } }
        pairs.withUnsafeBufferPointer { mdcore_set_alert_titles(ctx, $0.baseAddress, alertTitles.count) }
        titleStorage.forEach { free($0) }
    }

    /// The words of the messages of a diagram that has an error, the
    /// ones of the web page (`MarkdownHTML.diagramMessagesJS`).
    nonisolated static func giveFigureMessages(to ctx: UnsafeMutableRawPointer?) {
        let words = [
            NSLocalizedString("The diagram could not be drawn.", comment: "Mermaid diagram error"),
            NSLocalizedString("This diagram type is not supported.", comment: "Mermaid diagram error"),
            NSLocalizedString("The diagram has a syntax error.", comment: "Mermaid diagram error"),
            NSLocalizedString("The diagram is not valid.", comment: "Mermaid diagram error"),
            NSLocalizedString("The diagram is too large to draw.", comment: "Mermaid diagram error"),
            NSLocalizedString("This diagram is empty.", comment: "Shown for a Mermaid code block with no source"),
            NSLocalizedString("Line %d, column %d", comment: "Position of a Mermaid diagram error: line, then column"),
            NSLocalizedString("Details", comment: "Title of a collapsible <details> section of raw HTML that has no <summary>"),
        ].map { strdup($0) }
        defer { words.forEach { free($0) } }
        var messages = mdcore_figure_messages(
            other: words[0], unsupported: words[1], syntax: words[2], semantic: words[3],
            limit: words[4], empty: words[5], position: words[6], details: words[7]
        )
        mdcore_set_figure_messages(ctx, &messages)
    }

    /// The diagram whose drawing is at a point of the page, or none, or
    /// `busy`: the core works on a frame, and the call does not wait.
    private enum FigureLookup {
        case found(mdcore_figure)
        case none
        case busy
    }

    private func lookUpFigure(at point: NSPoint) -> FigureLookup {
        guard hasDocument else { return .none }
        var found = mdcore_figure()
        switch mdcore_figure_at(ctx, point.x, point.y, &found) {
        case 1: return .found(found)
        case 0: return .none
        default: return .busy
        }
    }

    /// The diagram whose drawing is at a point of the page. While the
    /// core works on a frame: the one whose pills show, when the point is
    /// on it (the pointer was on it at the last look); else `busy`.
    private func figureTarget(at point: NSPoint) -> FigureLookup {
        let lookup = lookUpFigure(at: point)
        switch lookup {
        case .found, .none: return lookup
        case .busy:
            guard let target = pillTarget, target.isDiagram, target.revision == layoutRevision,
                  target.frame.contains(point) else { return .busy }
            var figure = mdcore_figure()
            figure.block = target.id
            figure.x = target.frame.minX
            figure.y = target.frame.minY
            figure.width = target.frame.width
            figure.height = target.frame.height
            return .found(figure)
        }
    }

    /// The diagram whose drawing is at a point of the page, or nil (also
    /// while the core is busy with no pills on the point).
    fileprivate func figure(at point: NSPoint) -> mdcore_figure? {
        if case let .found(figure) = figureTarget(at: point) { return figure }
        return nil
    }

    /// The pointer is on the drawing of a diagram at `point` of the page,
    /// or on none (`nil`): its pills show, or go. Not while a button is
    /// down: the reader drags the drawing, or selects text.
    fileprivate func hoverFigure(_ point: NSPoint?) {
        guard let point, NSEvent.pressedMouseButtons == 0 else { return leavePills(diagram: true) }
        switch lookUpFigure(at: point) {
        case let .found(figure): showPills(on: pillTarget(of: figure))
        case .none: leavePills(diagram: true)
        case .busy: retryPointerShapeSoon()
        }
    }

    /// The pills of a diagram: its frame in the page, and its zoom.
    private func pillTarget(of figure: mdcore_figure) -> PillTarget {
        PillTarget(isDiagram: true, id: figure.block,
                   frame: NSRect(x: figure.x, y: figure.y, width: figure.width, height: figure.height),
                   level: "\(figure.percent)%", revision: layoutRevision)
    }

    /// The pills of a diagram again, from the core: its frame after a new
    /// layout, its zoom after a step.
    private func refreshFigurePills(_ block: Int) {
        var figure = mdcore_figure()
        guard mdcore_figure_place(ctx, block, &figure) else { return hidePills() }
        pillTarget = pillTarget(of: figure)
        placePills()
    }

    /// A button of the pills, as the web page runs it (`runHudAction`).
    fileprivate func figureAction(_ act: String, block: Int) {
        var figure = mdcore_figure()
        guard mdcore_figure_place(ctx, block, &figure) else { return }
        let middle = NSPoint(x: figure.x + figure.width / 2, y: figure.y + figure.height / 2)
        switch act {
        case "in": zoomFigure(block, by: Self.figureZoomIn, at: middle)
        case "out": zoomFigure(block, by: Self.figureZoomOut, at: middle)
        case "reset":
            if mdcore_figure_reset(ctx, block) { figureDidZoom(block) }
        case "copy": copyFigureSource(block)
        case "popup": openFigureInWindow(figure)
        default: break
        }
    }

    /// The steps of the buttons, as the web page has them.
    static let figureZoomIn = 1.25
    static let figureZoomOut = 0.8

    /// Zooms a diagram at a point of the page.
    fileprivate func zoomFigure(_ block: Int, by factor: Double, at point: NSPoint) {
        guard factor.isFinite, factor > 0, mdcore_figure_zoom(ctx, block, factor, point.x, point.y) else { return }
        figureDidZoom(block)
    }

    /// Command or Control with the wheel over a diagram zooms it at the
    /// pointer, as in the web page (`onWheel`: e^(-dy/100), dy in CSS
    /// pixels, down positive; a wheel of lines has 40 of them for each).
    /// From the window's monitor (`noteScroll`), which takes the event
    /// then: the page has no `scrollWheel` of its own, which would turn
    /// off responsive scrolling for all of it. True for a zoom.
    fileprivate func zoomFigureByWheel(_ event: NSEvent) -> Bool {
        guard !event.modifierFlags.intersection([.command, .control]).isEmpty, event.scrollingDeltaY != 0,
              let content = window?.contentView,
              // On the page, and not on another view over it (a toolbar).
              let hit = content.hitTest(content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow),
              hit.isDescendant(of: self) else { return false }
        let point = page.convert(event.locationInWindow, from: nil)
        guard let figure = figure(at: point) else { return false }
        let dy = -event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 40)
        zoomFigure(figure.block, by: exp(-dy * 0.01), at: point)
        return true
    }

    private func figureDidZoom(_ block: Int) {
        setNeedsDraw()
        // Only the pills that show: a wheel zooms with no hover.
        guard pillTarget?.isDiagram == true, pillTarget?.id == block else { return }
        refreshFigurePills(block)
    }

    /// A drag on a diagram moves its drawing.
    fileprivate func panFigure(_ block: Int, by dx: CGFloat, _ dy: CGFloat) {
        if mdcore_figure_pan(ctx, block, dx, dy) { setNeedsDraw() }
    }

    /// A double click on a diagram: back to 100 %, or two times larger at
    /// the pointer (`onDoubleClick`).
    fileprivate func doubleClickFigure(_ block: Int, at point: NSPoint) {
        var figure = mdcore_figure()
        guard mdcore_figure_place(ctx, block, &figure) else { return }
        if figure.percent != 100 {
            if mdcore_figure_reset(ctx, block) { figureDidZoom(block) }
        } else {
            zoomFigure(block, by: 2, at: point)
        }
    }

    /// Copies the text of a diagram, with no white space at its end, as
    /// the web page copies it.
    private func copyFigureSource(_ block: Int) {
        guard let text = figureSource(block) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// The text of a diagram, with no white space at its end. `nil` for
    /// a block with none.
    private func figureSource(_ block: Int) -> String? {
        // Of the whole document: a large one can still be loading.
        finishLoading()
        var length = 0
        guard let bytes = mdcore_figure_source(ctx, block, &length), length > 0 else { return nil }
        return String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self)
    }

    #if DEBUG
    /// Debug builds launched with `-MarkdownPreview.debugFigureControls
    /// "block,act,..."` show the pills of the diagram of that block and
    /// run the actions ("in", "out", "reset", "pan:dx:dy", "wheel:dy",
    /// "pinch:m"), for a check on a hidden display, which sends no pointer
    /// to the app.
    fileprivate func debugFigureControls() {
        guard let value = UserDefaults.standard.string(forKey: "MarkdownPreview.debugFigureControls") else { return }
        let parts = value.split(separator: ",").map(String.init)
        var figure = mdcore_figure()
        guard let block = parts.first.flatMap({ Int($0) }), mdcore_figure_place(ctx, block, &figure) else { return }
        let middle = NSPoint(x: figure.x + figure.width / 2, y: figure.y + figure.height / 2)
        for act in parts.dropFirst() {
            let words = act.split(separator: ":").map(String.init)
            switch words.first {
            case "pan" where words.count == 3:
                panFigure(block, by: Double(words[1]) ?? 0, Double(words[2]) ?? 0)
            case "wheel" where words.count == 2:
                zoomFigure(block, by: exp(-(Double(words[1]) ?? 0) * 0.01), at: middle)
            case "pinch" where words.count == 2:
                zoomFigure(block, by: exp(Double(words[1]) ?? 0), at: middle)
            default:
                figureAction(act, block: block)
            }
        }
        var placed = mdcore_figure()
        guard mdcore_figure_place(ctx, block, &placed) else { return }
        pillTarget = pillTarget(of: placed)
        placePills()
        blockHUD?.isHidden = false
    }
    #endif

    /// The diagram in a window of its own, the one of the web page
    /// (`NativeRendererAppParts.presentDiagram`), with the title of the heading above it
    /// and the text of the diagram for the Share and Copy of that window.
    private func openFigureInWindow(_ figure: mdcore_figure) {
        // Of the whole document: a large one can still be loading.
        finishLoading()
        var length = 0
        guard let bytes = mdcore_figure_markup(ctx, figure.block, &length), length > 0 else { return }
        let svg = String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self)
        let frame = NSRect(x: figure.x, y: figure.y, width: figure.width, height: figure.height)
        appParts?.presentDiagram(svg: svg, source: figureSource(figure.block) ?? "", title: sectionTitle(atTop: figure.y),
                                 of: self, sourceFrame: screenFrameSource(of: frame))
    }
}

/// Draws the pixels of the figures of a view of the core
/// (`mdcore_draw_figures`) off the main thread. It holds the core and
/// not the view: the view closes it (`close`) before the core goes. A
/// draw that runs then stops after the figure that it draws, so the view
/// waits for a few milliseconds and not for all the figures that wait.
private nonisolated final class NativeFigureDrawer: @unchecked Sendable {
    /// One queue for the figures of all views: a draw is work of the
    /// processor, and a few at a time are enough.
    static let queue = DispatchQueue(label: "md-preview.native-figures", qos: .userInitiated)

    private let ctx: UnsafeMutableRawPointer?
    /// Held for all of a draw: `close` waits for the one that runs.
    private let drawLock = NSLock()
    private var closed = false
    /// Held for a moment: a draw is on the queue and has not started.
    private let queuedLock = NSLock()
    private var queued = false

    init(ctx: UnsafeMutableRawPointer?) {
        self.ctx = ctx
    }

    /// True when no draw waits on the queue: the caller puts one there.
    func queueDraw() -> Bool {
        queuedLock.lock()
        defer { queuedLock.unlock() }
        if queued { return false }
        queued = true
        return true
    }

    /// True when the core got pixels: the next frame shows them.
    func draw() -> Bool {
        queuedLock.lock()
        queued = false
        queuedLock.unlock()
        drawLock.lock()
        defer { drawLock.unlock() }
        guard !closed, let ctx else { return false }
        return mdcore_draw_figures(ctx)
    }

    func close() {
        guard let ctx else { return }
        // With no lock: the draw that runs holds it.
        mdcore_stop_figures(ctx)
        drawLock.lock()
        closed = true
        drawLock.unlock()
    }
}

/// A scroll view over the card of a code block: the system's scrolling
/// for the block (the wheel, the trackpad with its momentum, the bounce at
/// the ends) and its scroller. It holds an empty view as wide as the
/// lines; the core draws the text where the scroll view is (`scrolled`).
/// It takes the pointer on its scroller and a sideways scroll over the
/// card (`NativeRendererView.noteScroll`; in a window of one table, also
/// below the card, down to its scroller); a click on the text goes to the
/// page. No `scrollWheel` of its own: that would turn off AppKit's
/// responsive scrolling for it.
private final class CodeScrollView: NSScrollView {
    /// The number of its block in the core.
    var id = 0
    /// The content moved to x (points from the left): from a scroll, a
    /// drag on the scroller, or a bounce at an end.
    var scrolled: ((CodeScrollView, CGFloat) -> Void)?
    /// The scroll under way is sideways over this block (`noteScroll`).
    var takesScroll = false
    /// While `show` moves the content: no report of it.
    private var syncing = false

    init() {
        super.init(frame: .zero)
        drawsBackground = false
        contentView.drawsBackground = false
        hasHorizontalScroller = true
        hasVerticalScroller = false
        autohidesScrollers = true
        verticalScrollElasticity = .none
        // Clear of the round corners of the card.
        scrollerInsets = NSEdgeInsets(top: 0, left: 12, bottom: 2, right: 12)
        documentView = NSView()
        contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(contentMoved),
                                               name: NSView.boundsDidChangeNotification, object: contentView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Over `card` (in the page), for content that can go `mostX` past
    /// it, at `scrollX`. A move that did not come from the scroll view
    /// (the caret) shows the scroller for a moment, as a scroll view does.
    func show(card: NSRect, scrollX: CGFloat, mostX: CGFloat) {
        syncing = true
        defer { syncing = false }
        if frame != card { frame = card }
        let size = NSSize(width: card.width + mostX, height: card.height)
        if documentView?.frame.size != size { documentView?.setFrameSize(size) }
        if abs(contentView.bounds.origin.x - scrollX) > 0.25 {
            contentView.scroll(to: NSPoint(x: scrollX, y: 0))
            reflectScrolledClipView(contentView)
            if !isHidden { flashScrollers() }
        }
        if isHidden { isHidden = false }
    }

    @objc private func contentMoved() {
        guard !syncing else { return }
        scrolled?(self, contentView.bounds.origin.x)
    }

    /// The scroller takes the pointer, and a sideways scroll over the card
    /// comes here; a click on the text and each other scroll go to the
    /// page under it.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        if let scroller = horizontalScroller, hit.isDescendant(of: scroller) { return hit }
        return takesScroll && NSApp.currentEvent?.type == .scrollWheel ? self : nil
    }
}

#if DEBUG
// MARK: - For the pinch check

extension NativeRendererView {
    /// What the pinch check (`NativeRendererView+PinchCheck.swift`) reads
    /// and does of the view's own state.
    static var pageKeepsResponsiveScrolling: Bool { PageArea.isCompatibleWithResponsiveScrolling }
    var pinchCheckOffset: CGFloat { scrollView.contentView.bounds.minY }
    func pinchCheckScroll(toY y: CGFloat) { scroll(toY: y) }
    /// How many times the core emptied its glyph cache.
    var glyphCacheEmpties: Int { ctx.map { Int(mdcore_glyph_cache_empties($0)) } ?? 0 }
    /// The first diagram of the document (its block, frame, and zoom), or nil.
    func pinchCheckFirstFigure() -> mdcore_figure? {
        var figure = mdcore_figure()
        for block in 0..<20_000 where mdcore_figure_place(ctx, block, &figure) { return figure }
        return nil
    }
    /// A diagram of a block again: its zoom now.
    func pinchCheckFigure(_ block: Int) -> mdcore_figure? {
        var figure = mdcore_figure()
        return mdcore_figure_place(ctx, block, &figure) ? figure : nil
    }
    func pinchCheckIsOnFigure(_ point: NSPoint) -> Bool { figure(at: point) != nil }
}
#endif

/// No content of its own: it shows the system's Translate panel for a
/// text, at its frame, and says when the panel closed.
private struct TranslationAnchor: View {
    let text: String
    let closed: () -> Void
    @State private var shows = false

    var body: some View {
        Color.clear
            .translationPresentation(isPresented: $shows, text: text)
            .onAppear { shows = true }
            .onChange(of: shows) { _, now in if !now { closed() } }
    }
}

// MARK: - Writing Tools

/// Writing Tools for the selected text, with the system's coordinator for
/// a view that draws its own text. The limited behavior: the results
/// show in the system's panel, with no animation of the page; in Edit
/// Mode the panel's Replace puts its text in the place of the selected
/// source, as one step of Undo. Read mode gives the text that the page
/// shows and takes nothing back.
@available(macOS 15.2, *)
extension NativeRendererView: @preconcurrency NSWritingToolsCoordinator.Delegate {
    func writingToolsCoordinator(_ writingToolsCoordinator: NSWritingToolsCoordinator,
                                 requestsContextsFor scope: NSWritingToolsCoordinator.ContextScope,
                                 completion: @escaping @Sendable ([NSWritingToolsCoordinator.Context]) -> Void) {
        finishLoading()
        writingToolsSource = nil
        // Edit Mode: the source of the selection, which a Replace takes
        // back. Read mode: the text that the page shows.
        let part = isEditable ? selectionPart : nil
        guard let text = part?.text ?? (isEditable ? nil : selectedText) else { return completion([]) }
        let context = NSWritingToolsCoordinator.Context(attributedString: NSAttributedString(string: text),
                                                        range: NSRange(location: 0, length: text.utf16.count))
        if let part { writingToolsSource = (context.identifier, part.text, part.start) }
        completion([context])
    }

    func writingToolsCoordinator(_ writingToolsCoordinator: NSWritingToolsCoordinator,
                                 replace range: NSRange,
                                 in context: NSWritingToolsCoordinator.Context,
                                 proposedText replacementText: NSAttributedString,
                                 reason: NSWritingToolsCoordinator.TextReplacementReason,
                                 animationParameters: NSWritingToolsCoordinator.AnimationParameters?,
                                 completion: @escaping @Sendable (NSAttributedString?) -> Void) {
        guard var held = writingToolsSource, held.id == context.identifier,
              let part = Range(range, in: held.text),
              // The core refuses the edit when the source there changed
              // since Writing Tools read it.
              replacePart(at: held.start + held.text[..<part.lowerBound].utf8.count,
                          was: String(held.text[part]), with: replacementText.string) else { return completion(nil) }
        held.text.replaceSubrange(part, with: replacementText.string)
        writingToolsSource = held
        completion(replacementText)
    }

    // The selection stays as it is: the panel shows the results.
    func writingToolsCoordinator(_ writingToolsCoordinator: NSWritingToolsCoordinator,
                                 select ranges: [NSValue],
                                 in context: NSWritingToolsCoordinator.Context,
                                 completion: @escaping @Sendable () -> Void) {
        completion()
    }

    /// Where the panel goes: at the selected text.
    func writingToolsCoordinator(_ writingToolsCoordinator: NSWritingToolsCoordinator,
                                 requestsBoundingBezierPathsFor range: NSRange,
                                 in context: NSWritingToolsCoordinator.Context,
                                 completion: @escaping @Sendable ([NSBezierPath]) -> Void) {
        completion(selectionBounds.map { [NSBezierPath(rect: convert($0, from: page))] } ?? [])
    }

    // No animation of the page in the limited behavior: no underline, no
    // preview, and the steps of an animation end at once.

    func writingToolsCoordinator(_ writingToolsCoordinator: NSWritingToolsCoordinator,
                                 requestsUnderlinePathsFor range: NSRange,
                                 in context: NSWritingToolsCoordinator.Context,
                                 completion: @escaping @Sendable ([NSBezierPath]) -> Void) {
        completion([])
    }

    func writingToolsCoordinator(_ writingToolsCoordinator: NSWritingToolsCoordinator,
                                 prepareFor textAnimation: NSWritingToolsCoordinator.TextAnimation,
                                 for range: NSRange,
                                 in context: NSWritingToolsCoordinator.Context,
                                 completion: @escaping @Sendable () -> Void) {
        completion()
    }

    func writingToolsCoordinator(_ writingToolsCoordinator: NSWritingToolsCoordinator,
                                 requestsPreviewFor textAnimation: NSWritingToolsCoordinator.TextAnimation,
                                 of range: NSRange,
                                 in context: NSWritingToolsCoordinator.Context,
                                 completion: @escaping @Sendable ([NSTextPreview]?) -> Void) {
        completion(nil)
    }

    func writingToolsCoordinator(_ writingToolsCoordinator: NSWritingToolsCoordinator,
                                 requestsPreviewFor rect: NSRect,
                                 in context: NSWritingToolsCoordinator.Context,
                                 completion: @escaping @Sendable (NSTextPreview?) -> Void) {
        completion(nil)
    }

    func writingToolsCoordinator(_ writingToolsCoordinator: NSWritingToolsCoordinator,
                                 finish textAnimation: NSWritingToolsCoordinator.TextAnimation,
                                 for range: NSRange,
                                 in context: NSWritingToolsCoordinator.Context,
                                 completion: @escaping @Sendable () -> Void) {
        completion()
    }
}
