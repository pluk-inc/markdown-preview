import AppKit
import MDCore

/// The controls on the edges of a table in native Edit Mode that open
/// the menu of a column (on the top edge, over the column) and of a row
/// (on the left edge, beside the row). A control shows only while the
/// pointer is near its edge. A press selects the column or the row in
/// the page and opens its menu. While a menu is open, a second pair of
/// controls follows the pointer, so a press on another column or row
/// opens that menu at once.
@MainActor
final class TableHandles {

    /// The cell under the pointer, with its rectangles in the host's
    /// coordinates. The row is only there near the left edge of the
    /// table (`cell.row` is below 0 else).
    struct Target {
        var cell: mdcore_table_cell
        var columnFrame: NSRect   // the column, all rows that are laid out
        var rowFrame: NSRect?     // the row, all columns
        var tableFrame: NSRect
        /// The pointer, in the host's coordinates.
        var pointer: NSPoint
    }

    /// What is under the pointer; `busy` when the core cannot say now.
    enum Pointer {
        case busy, none, cell(Target)
    }

    /// How near the top edge of a table the pointer is for the control of
    /// a column, and how near the left edge for the control of a row.
    private static let nearTop: CGFloat = 8, nearLeft: CGFloat = 10
    /// How far a point on a control can be from the edge that the control
    /// is on: the host looks that far into the table for the cell of a
    /// pointer that is on a control and out of the table.
    static let reach = HandleControl.thickness / 2 + HandleControl.slack + 1
    /// How far from the left edge of a table the host needs the row of
    /// the pointer: where the control of a row shows or has the pointer.
    static let rowBand = 2 * reach

    private weak var host: NativeRendererView?
    private let columnControl = HandleControl(vertical: false)
    private let rowControl = HandleControl(vertical: true)
    /// The second pair, for the cell under the pointer while a menu is
    /// open: the pair of the open menu stays where it is.
    private let hoverColumnControl = HandleControl(vertical: false)
    private let hoverRowControl = HandleControl(vertical: true)
    private let controls: [HandleControl]
    private var hoverTarget: Target?
    private var target: Target?

    init(host: NativeRendererView, above sibling: NSView) {
        self.host = host
        controls = [columnControl, rowControl, hoverColumnControl, hoverRowControl]
        var below = sibling
        for control in controls {
            control.isHidden = true
            host.addSubview(control, positioned: .above, relativeTo: below)
            below = control
        }
        columnControl.onPress = { [weak self] in self?.openMenu(column: true) }
        rowControl.onPress = { [weak self] in self?.openMenu(column: false) }
        columnControl.setAccessibilityLabel(NSLocalizedString("Column", comment: "Table context menu submenu"))
        rowControl.setAccessibilityLabel(NSLocalizedString("Row", comment: "Table context menu submenu"))
    }

    /// How far from the pointer the host looks for the cell: a pointer on
    /// a control can be a little out of the table, and the look goes
    /// into the table from the edge of the control. While a menu is
    /// open, the controls are the ones of the second pair.
    func probe(at pointer: NSPoint) -> NSSize {
        let pair = open == nil ? (columnControl, rowControl) : (hoverColumnControl, hoverRowControl)
        if pair.0.reaches(pointer) { return NSSize(width: 0, height: Self.reach) }
        if pair.1.reaches(pointer) { return NSSize(width: Self.reach, height: 0) }
        return .zero
    }

    /// True for a pointer that is in the row and the column of before,
    /// near the left edge of the table: the controls are for the same
    /// cell, and the host does not ask the core, for which the row of a
    /// table of many rows is a walk of its rows.
    func follows(_ pointer: NSPoint) -> Bool {
        guard open == nil, !waits, current, let t = target, let row = t.rowFrame, row.contains(pointer),
              t.columnFrame.minX <= pointer.x, pointer.x < t.columnFrame.maxX,
              pointer.x - t.tableFrame.minX <= Self.rowBand else { return false }
        target?.pointer = pointer
        show(target)
        return true
    }

    /// False after a new layout, until the core gave the places again.
    private var current = false

    func layoutChanged() {
        current = false
        // While a menu is open: the second pair is for a cell that can be
        // at another place now. It goes, and a press on its place does
        // nothing until the next look of the timer places it again.
        guard open != nil else { return }
        lastPointer = nil
        clearHover()
    }

    /// Shows the controls for a cell, or none.
    func show(_ new: Target?) {
        guard open == nil, !waits else { return }
        target = new
        current = true
        guard let new else { return hide() }
        place(columnControl, rowControl, for: new)
    }

    /// The page moved under the controls: they go, and come back at the
    /// right place with the next look at the pointer. Not while a menu
    /// is open, which a scroll does not happen in.
    func hide() {
        guard open == nil, !waits else { return }
        target = nil
        controls.forEach { $0.isHidden = true }
    }

    /// Puts a pair of controls on the edges of the table of a cell, and
    /// shows each one only for a pointer near its edge or on it.
    private func place(_ columnControl: HandleControl, _ rowControl: HandleControl, for t: Target) {
        // Nothing over the toolbar, and nothing out of the view.
        guard let visible = host?.tableControlsArea else { return }
        func show(_ control: HandleControl, at center: NSPoint, near: Bool) {
            control.center(on: center)
            control.isHidden = !(near || control.reaches(t.pointer)) || !visible.contains(control.frame)
        }
        // Over the part of the column that shows: a table that scrolls
        // sideways can have a part of a column out of the view.
        let shownColumn = t.columnFrame.intersection(visible)
        show(columnControl, at: NSPoint(x: shownColumn.midX, y: t.tableFrame.minY),
             near: !shownColumn.isEmpty && abs(t.pointer.y - t.tableFrame.minY) <= Self.nearTop)
        guard let row = t.rowFrame else { return rowControl.isHidden = true }
        show(rowControl, at: NSPoint(x: t.tableFrame.minX, y: row.midY),
             near: abs(t.pointer.x - t.tableFrame.minX) <= Self.nearLeft)
    }

    // MARK: - The menu

    /// The cell of the open menu, and if the menu is the one of its column.
    private var open: (target: Target, column: Bool)?
    private weak var shownMenu: NSMenu?
    /// The control of the second pair that a press was on while the menu
    /// was open: true for the one of a column.
    private var pressedOn: Bool?

    private func openMenu(column: Bool) {
        guard let host, host.isEditable, let t = target else { return }
        // The press that closed the menu: the system gives it to no
        // view. One on another control opens that control's menu at
        // once, with no second press.
        if let next = track(host.tableMenu(t.cell, column: column), of: t, column: column, in: host) {
            DispatchQueue.main.async { [weak self] in self?.reopen(next.target, column: next.column) }
        }
    }

    /// A press on a control of the second pair closed a menu, and its
    /// control waits for its own menu: the controls stay as they are.
    private var waits = false

    /// Opens the menu of a control that a press was on while another
    /// menu was open: when the button is up. A menu that opens with the
    /// button down closes again with the release of the button.
    private func reopen(_ next: Target, column: Bool) {
        guard open == nil, !waits else { return }
        show(next)
        let control = column ? columnControl : rowControl
        control.isHidden = false
        guard NSEvent.pressedMouseButtons & 1 != 0 else { return openMenu(column: column) }
        waits = true
        control.pressed = true
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.openWhenReleased(column: column) }
        }
        releaseTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private var releaseTimer: Timer?

    private func openWhenReleased(column: Bool) {
        guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
        releaseTimer?.invalidate()
        releaseTimer = nil
        waits = false
        openMenu(column: column)
    }

    /// Shows a menu below its control, as a pull-down, until it closes.
    /// Returns the control that the press that closed it was on, if that
    /// is one of the second pair.
    private func track(_ menu: NSMenu, of t: Target, column: Bool, in host: NativeRendererView) -> (target: Target, column: Bool)? {
        let control = column ? columnControl : rowControl
        open = (t, column)
        // After `open`: the selection is a change of the page, and the
        // controls stay through a change while a menu is open.
        host.selectTable(t.cell, column: column)
        // The other control of this cell goes: the second pair shows what
        // is under the pointer while the menu is open.
        (column ? rowControl : columnControl).isHidden = true
        // The menu has the events while it is open: a timer of the modes
        // that the menu runs in looks at the pointer.
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.followPointer() }
        }
        RunLoop.main.add(timer, forMode: .common)
        shownMenu = menu
        control.pressed = true
        menu.popUp(positioning: nil, at: NSPoint(x: control.frame.minX, y: control.frame.maxY + 4), in: host)
        control.pressed = false
        timer.invalidate()
        lastPointer = nil

        // The timer saw the press (`pressedOn`), or the press was between
        // two looks of the timer: then the pointer is on the control now.
        let point = host.pointerNow()
        let closedByPress = pressedOn != nil || NSApp.currentEvent?.type == .leftMouseDown
            || NSApp.currentEvent?.type == .leftMouseUp || NSEvent.pressedMouseButtons & 1 != 0
        var next: (target: Target, column: Bool)?
        if closedByPress, let hovered = hoverTarget, let onColumn = pressedOn
            ?? (hoverColumnControl.reaches(point) ? true : hoverRowControl.reaches(point) ? false : nil) {
            next = (hovered, onColumn)
        }
        pressedOn = nil
        hoverColumnControl.pressed = false
        hoverRowControl.pressed = false
        clearHover()
        open = nil
        host.updatePointerShape()
        return next
    }

    private func clearHover() {
        hoverTarget = nil
        hoverColumnControl.isHidden = true
        hoverRowControl.isHidden = true
    }

    /// The place of the pointer and the state of its button at the last
    /// look of the timer: a pointer that did not move asks nothing.
    private var lastPointer: (NSPoint, Int)?

    /// While a menu is open: the second pair follows the pointer.
    private func followPointer() {
        let now = (NSEvent.mouseLocation, NSEvent.pressedMouseButtons)
        if let last = lastPointer, last == now { return }
        guard let open, let host else { return }
        let pointer = host.pointerNow()
        let look = host.tableTarget(at: pointer, probe: probe(at: pointer))
        // The core works on a frame: the pair stays, and the next look
        // asks again.
        if case .busy = look { return }
        lastPointer = now
        guard case .cell(let t) = look else { return clearHover() }
        // A press on a control of the second pair, seen here: the menu
        // takes the press and closes, and gives it to no view. The pair
        // stays as it is, and the menu closes now.
        if now.1 & 1 != 0, hoverTarget != nil {
            if pressedOn != nil { return }
            for (control, isColumn) in [(hoverColumnControl, true), (hoverRowControl, false)] where control.reaches(t.pointer) {
                pressedOn = isColumn
                control.pressed = true
                shownMenu?.cancelTrackingWithoutAnimation()
                return
            }
        }
        hoverTarget = t
        place(hoverColumnControl, hoverRowControl, for: t)
        // Not a second one on the control of the open menu.
        let sameTable = t.cell.id == open.target.cell.id
        if sameTable, open.column, t.cell.column == open.target.cell.column { hoverColumnControl.isHidden = true }
        if sameTable, !open.column, t.cell.row == open.target.cell.row { hoverRowControl.isHidden = true }
    }
}

/// A small control with three dots, on the surface of the page's pills
/// (glass on macOS 26, a material before it). A press opens the menu at
/// once (mouse down, as a pull-down). It has the accent color only while
/// its menu is open: the pointer on it changes nothing.
private final class HandleControl: NSView {
    static let thickness: CGFloat = 14, length: CGFloat = 26
    /// How far out of a control a point still is on it.
    static let slack: CGFloat = 4

    var onPress: (() -> Void)?
    /// The menu of the control is open.
    var pressed: Bool {
        get { dots.pressed }
        set { dots.pressed = newValue }
    }
    private let dots: Dots

    init(vertical: Bool) {
        dots = Dots(vertical: vertical)
        let size = vertical ? NSSize(width: Self.thickness, height: Self.length) : NSSize(width: Self.length, height: Self.thickness)
        super.init(frame: NSRect(origin: .zero, size: size))
        for view in [BlockGlassHUD.surface(cornerRadius: Self.thickness / 2), dots] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.menuButton)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Puts the middle of the control on a point of the view above it.
    func center(on point: NSPoint) {
        setFrameOrigin(NSPoint(x: (point.x - frame.width / 2).rounded(), y: (point.y - frame.height / 2).rounded()))
    }

    /// True for a point of the view above that is on the control, or a
    /// little out of it. False for a control that does not show.
    func reaches(_ point: NSPoint) -> Bool {
        !isHidden && frame.insetBy(dx: -Self.slack, dy: -Self.slack).contains(point)
    }

    /// Not a hidden one: the view above asks each of its views, and a
    /// hidden control of the second pair is over the one that shows.
    override func hitTest(_ point: NSPoint) -> NSView? { !isHidden && frame.contains(point) ? self : nil }
    override func mouseDown(with event: NSEvent) { onPress?() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }
    override func accessibilityPerformPress() -> Bool { onPress?(); return true }

    /// The dots, and under them the accent color while the menu is open.
    private final class Dots: NSView {
        private let vertical: Bool
        var pressed = false { didSet { needsDisplay = true } }

        init(vertical: Bool) {
            self.vertical = vertical
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func draw(_ dirtyRect: NSRect) {
            if pressed {
                NSColor.controlAccentColor.setFill()
                NSBezierPath(roundedRect: bounds, xRadius: HandleControl.thickness / 2, yRadius: HandleControl.thickness / 2).fill()
            }
            (pressed ? NSColor.white : NSColor.secondaryLabelColor).setFill()
            let diameter: CGFloat = 3, step: CGFloat = 5.5
            for i in -1...1 {
                let x = bounds.midX + (vertical ? 0 : CGFloat(i) * step)
                let y = bounds.midY + (vertical ? CGFloat(i) * step : 0)
                NSBezierPath(ovalIn: NSRect(x: x - diameter / 2, y: y - diameter / 2, width: diameter, height: diameter)).fill()
            }
        }
    }
}
