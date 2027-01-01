//
//  DocumentWindowController+Toolbar.swift
//  md-preview
//
//  Toolbar construction: the NSToolbarDelegate methods and the item factories.
//

import Cocoa
import SwiftUI

extension NSToolbarItem.Identifier {
    static let openActions = NSToolbarItem.Identifier("OpenActions")
    static let openWith = NSToolbarItem.Identifier("OpenWith")
    static let openInLLM = NSToolbarItem.Identifier("OpenInLLM")
    static let inspector = NSToolbarItem.Identifier("Inspector")
    static let share = NSToolbarItem.Identifier("Share")
    static let search = NSToolbarItem.Identifier("Search")
    static let searchForDocument = NSToolbarItem.Identifier("SearchForDocument")
    /// The sidebar show/hide toggle. The raw value predates the mode picker
    /// and is kept so saved toolbar layouts still resolve.
    static let sidebarMenu = NSToolbarItem.Identifier("SidebarMenu")
    static let sidebarMode = NSToolbarItem.Identifier("SidebarMode")
    static let printDocument = NSToolbarItem.Identifier("PrintDocument")
    static let exportDocument = NSToolbarItem.Identifier("ExportDocument")
    static let exportPDF = NSToolbarItem.Identifier("ExportPDF")
    static let copyMarkdown = NSToolbarItem.Identifier("CopyMarkdown")
    static let zoom = NSToolbarItem.Identifier("Zoom")
    static let themesAndSettings = NSToolbarItem.Identifier("ThemesAndSettings")
    static let editDocument = NSToolbarItem.Identifier("EditDocument")
    static let navigation = NSToolbarItem.Identifier("Navigation")
    static let alwaysOnTop = NSToolbarItem.Identifier("AlwaysOnTop")
}

private extension Array where Element == NSToolbarItem.Identifier {
    mutating func insertAfterOpenActions(_ identifier: NSToolbarItem.Identifier) {
        guard let index = firstIndex(of: .openActions) else {
            append(identifier)
            return
        }
        insert(identifier, at: index + 1)
    }
}

extension DocumentWindowController {
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        // Inside the sidebar's titlebar area: the pane picker at the leading
        // edge, the show/hide toggle at the trailing edge next to the
        // separator. The tracking separator is available on every supported
        // macOS version and keeps these controls above the sidebar.
        // The toggle is the system item: AppKit lays it out correctly when
        // the sidebar section collapses, and it reaches
        // MainSplitViewController.toggleSidebar(_:) through the responder
        // chain.
        let leading: [NSToolbarItem.Identifier] = [
            .sidebarMode, .flexibleSpace, .toggleSidebar, .sidebarTrackingSeparator
        ]
        let identifiers: [NSToolbarItem.Identifier] = leading + [
            .navigation,
            .flexibleSpace,
            .openActions,
            .space,
            .themesAndSettings,
            .space,
            .inspector,
            .share,
            .editDocument,
            .search
        ]
        if #unavailable(macOS 26.0) {
            return identifiers.filter { $0 != .space }
        }
        return identifiers
    }

    /// Repair the old pre-26 default without resetting customized toolbars.
    func migrateLegacySidebarToolbarIfNeeded(in toolbar: NSToolbar) {
        guard #unavailable(macOS 26.0) else { return }
        let identifiers = toolbar.items.map(\.itemIdentifier)
        guard !identifiers.contains(.sidebarTrackingSeparator),
              Array(identifiers.prefix(2)) == [.toggleSidebar, .sidebarMode] else { return }
        toolbar.removeItem(at: 1)
        toolbar.removeItem(at: 0)
        let leading: [NSToolbarItem.Identifier] = [
            .sidebarMode, .flexibleSpace, .toggleSidebar, .sidebarTrackingSeparator
        ]
        for (index, identifier) in leading.enumerated() {
            toolbar.insertItem(withItemIdentifier: identifier, at: index)
        }
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        var identifiers: [NSToolbarItem.Identifier] = [
            .toggleSidebar,
            .sidebarMode,
            .sidebarTrackingSeparator,
            .navigation,
            .flexibleSpace,
            .space,
            .openActions,
            .openWith,
            .editDocument,
            .inspector,
            .share,
            .search,
            .searchForDocument,
            .printDocument,
            .exportPDF,
            .exportDocument,
            .copyMarkdown,
            .themesAndSettings,
            .zoom,
            .alwaysOnTop
        ]
        if hasLLMTargetsAvailable {
            identifiers.insertAfterOpenActions(.openInLLM)
        }
        return identifiers
    }

    /// Restore shared preferences into this window's independent toolbar.
    /// The "TB" keys are the ones of AppKit's configuration dictionary, which
    /// older versions saved; only those have the items in it.
    func restoreToolbarPreferences(_ toolbar: NSToolbar) {
        let defaults = UserDefaults.standard
        let display = defaults.dictionary(forKey: "MainToolbar.configuration")
            ?? defaults.dictionary(forKey: "NSToolbar Configuration MainToolbar")
        if let mode = (display?["TB Display Mode"] as? UInt).flatMap(NSToolbar.DisplayMode.init(rawValue:)) {
            toolbar.displayMode = mode
        }
        if let isShown = display?["TB Is Shown"] as? Bool { toolbar.isVisible = isShown }
        if let saved = defaults.stringArray(forKey: "MainToolbar.expandedItemIdentifiers")
            ?? display?["TB Item Identifiers"] as? [String] {
            toolbar.itemIdentifiers = saved.map { NSToolbarItem.Identifier($0) }
        }
    }

    /// Save migrations immediately, before another window can restore them.
    func observeAndPersistToolbarPreferences(_ toolbar: NSToolbar) {
        toolbarItemOrderPersistenceReady = true
        saveToolbarItemOrder(toolbar)
        saveToolbarDisplayPreferences(toolbar)
        toolbarPreferenceObservations = [
            toolbar.observe(\.displayMode) { [weak self] _, _ in
                DispatchQueue.main.async { [weak self] in
                    guard let self, let toolbar = self.documentWindow.toolbar else { return }
                    self.saveToolbarDisplayPreferences(toolbar)
                }
            },
            toolbar.observe(\.isVisible) { [weak self] _, _ in
                DispatchQueue.main.async { [weak self] in
                    guard let self, let toolbar = self.documentWindow.toolbar else { return }
                    self.saveToolbarDisplayPreferences(toolbar)
                }
            }
        ]
    }

    func toolbarWillAddItem(_ notification: Notification) {
        persistCustomizedToolbarItemOrder()
    }

    func toolbarDidRemoveItem(_ notification: Notification) {
        persistCustomizedToolbarItemOrder()
    }

    private func persistCustomizedToolbarItemOrder() {
        guard toolbarItemOrderPersistenceReady, !sidebarToolbarSyncInProgress else { return }
        // willAdd is delivered before insertion. Save after AppKit finishes
        // the operation, including reorder and default-set replacement.
        DispatchQueue.main.async { [weak self] in
            guard let self, let toolbar = self.documentWindow.toolbar else { return }
            self.saveToolbarItemOrder(toolbar)
            self.syncSidebarToolbarState()
        }
    }

    private func saveToolbarItemOrder(_ toolbar: NSToolbar) {
        let complete = SidebarToolbarItemOrder.complete(
            toolbar.items.map { $0.itemIdentifier.rawValue },
            removedPlacement: collapsedSidebarModePlacement
        )
        UserDefaults.standard.set(complete, forKey: "MainToolbar.expandedItemIdentifiers")
    }

    /// The canonical item order is saved only on item edits or initialization.
    /// Display changes in another window must not overwrite that shared order.
    private func saveToolbarDisplayPreferences(_ toolbar: NSToolbar) {
        UserDefaults.standard.set([
            "TB Display Mode": toolbar.displayMode.rawValue,
            "TB Is Shown": toolbar.isVisible
        ] as [String: Any], forKey: "MainToolbar.configuration")
    }

    func toolbar(_ toolbar: NSToolbar,
                 itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch itemIdentifier {
        case .sidebarMenu: return makeSidebarToggleItem()
        case .sidebarMode: return makeSidebarModeItem(willBeInsertedIntoToolbar: flag)
        case .navigation: return makeNavigationItem(willBeInsertedIntoToolbar: flag)
        case .openActions: return makeOpenActionsItem()
        case .openWith: return makeOpenWithItem()
        case .openInLLM:
            guard hasLLMTargetsAvailable else { return nil }
            return makeOpenInLLMItem()
        case .editDocument: return makeEditItem(willBeInsertedIntoToolbar: flag)
        case .inspector: return makeInspectorItem(willBeInsertedIntoToolbar: flag)
        case .alwaysOnTop: return makeAlwaysOnTopItem(willBeInsertedIntoToolbar: flag)
        case .share: return makeShareItem()
        case .search: return makeSearchItem(willBeInsertedIntoToolbar: flag)
        case .searchForDocument: return makeSearchForDocumentItem()
        case .printDocument: return makePrintItem()
        case .exportPDF: return makeExportPDFItem()
        case .exportDocument: return makeExportItem()
        case .copyMarkdown: return makeCopyItem()
        case .zoom: return makeZoomItem()
        case .themesAndSettings: return makeThemesAndSettingsItem()
        default: return nil
        }
    }

    /// The system's paired navigation control: an `NSToolbarItemGroup` built
    /// by the segmented convenience constructor, which is what draws the
    /// divider between the chevrons. `labels` stays nil — a non-nil labels
    /// array reserves per-segment label width and is what made the pair wider
    /// than the system's own back/forward.
    private func makeNavigationItem(willBeInsertedIntoToolbar: Bool) -> NSToolbarItem {
        let back = NSLocalizedString("Back", comment: "Navigation toolbar back button")
        let forward = NSLocalizedString("Forward", comment: "Navigation toolbar forward button")
        let backImage = NSImage(systemSymbolName: "chevron.backward", accessibilityDescription: back) ?? NSImage()
        let forwardImage = NSImage(systemSymbolName: "chevron.forward", accessibilityDescription: forward) ?? NSImage()

        let item = NSToolbarItemGroup(itemIdentifier: .navigation,
                                      images: [backImage, forwardImage],
                                      selectionMode: .momentary,
                                      labels: nil,
                                      target: self,
                                      action: #selector(navigateHistory(_:)))
        item.label = NSLocalizedString("Navigation", comment: "Navigation toolbar item label")
        item.paletteLabel = NSLocalizedString("Back and Forward", comment: "Navigation toolbar palette label")
        item.isNavigational = true
        // Keep both arrows visible when the toolbar runs out of room.
        item.controlRepresentation = .expanded
        item.autovalidates = false
        item.subitems.first?.toolTip = back
        item.subitems.last?.toolTip = forward

        if willBeInsertedIntoToolbar {
            navigationItem = item
        }
        applyNavigationState(to: item)
        return item
    }

    @objc private func navigateHistory(_ sender: NSToolbarItemGroup) {
        switch sender.selectedIndex {
        case 0:
            guard let entry = backHistory.last else { return }
            present(url: entry.url, intent: .back)
        case 1:
            guard let entry = forwardHistory.last else { return }
            present(url: entry.url, intent: .forward)
        default:
            break
        }
    }

    func updateNavigationItem() {
        guard let navigationItem else { return }
        applyNavigationState(to: navigationItem)
    }

    private func applyNavigationState(to item: NSToolbarItemGroup) {
        let hasHistory = !backHistory.isEmpty || !forwardHistory.isEmpty
        item.isHidden = !hasHistory
        item.isEnabled = hasHistory
        item.subitems.first?.isEnabled = !backHistory.isEmpty
        item.subitems.last?.isEnabled = !forwardHistory.isEmpty
    }

    /// A toggle as a plain NSButton hosted in a regular NSToolbarItem. On
    /// macOS 26 AppKit merges adjacent button-type controls onto one piece
    /// of glass but always gives an NSToolbarItemGroup its own, so a toggle
    /// built as a single-item group can never share glass with its
    /// neighbors. Built this way the toggles merge natively and stay
    /// individually movable in the customize palette.
    func makeToggleButtonItem(identifier: NSToolbarItem.Identifier,
                              image: NSImage,
                              label: String,
                              action: Selector) -> (item: NSToolbarItem, button: NSButton) {
        let item = NSToolbarItem(itemIdentifier: identifier)
        let button = NSButton(image: image, target: self, action: action)
        button.setButtonType(.pushOnPushOff)
        button.isBordered = true
        item.view = button
        item.label = label
        item.paletteLabel = label
        return (item, button)
    }

    private func makeInspectorItem(willBeInsertedIntoToolbar: Bool) -> NSToolbarItem {
        let (item, button) = makeToggleButtonItem(
            identifier: .inspector,
            image: inspectorImage(),
            label: NSLocalizedString("Inspector", comment: "Inspector toolbar item label"),
            action: #selector(toggleInspectorAction(_:))
        )
        item.paletteLabel = NSLocalizedString("Get Info", comment: "Inspector toolbar palette label")
        item.toolTip = NSLocalizedString("Show the inspector", comment: "Inspector toolbar item tooltip")
        button.toolTip = item.toolTip

        if willBeInsertedIntoToolbar {
            inspectorButton = button
            refreshInspectorToggleItem()
        } else {
            button.state = isInspectorToggleSelected ? .on : .off
        }
        return item
    }

    private func makeAlwaysOnTopItem(willBeInsertedIntoToolbar: Bool) -> NSToolbarItem {
        let (item, button) = makeToggleButtonItem(
            identifier: .alwaysOnTop,
            image: alwaysOnTopImage(),
            label: NSLocalizedString("Always on Top", comment: "Always on Top toolbar item label"),
            action: #selector(toggleAlwaysOnTop(_:))
        )
        item.toolTip = NSLocalizedString("Keep Markdown Preview windows in front of other apps",
                                         comment: "Always on Top toolbar item tooltip")
        button.toolTip = item.toolTip
        button.state = isAlwaysOnTop ? .on : .off

        if willBeInsertedIntoToolbar {
            alwaysOnTopButton = button
        }
        return item
    }

    private func alwaysOnTopImage() -> NSImage {
        let image = NSImage(systemSymbolName: "pin",
                            accessibilityDescription: NSLocalizedString("Always on Top", comment: "Always on Top toolbar image")) ?? NSImage()
        image.isTemplate = true
        return image
    }

    private func makeShareItem() -> NSToolbarItem {
        let item = ShareToolbarItem(itemIdentifier: .share)
        item.hasItems = { [weak self] in self?.currentMarkdown != nil }
        item.label = NSLocalizedString("Share", comment: "Share toolbar item label")
        item.paletteLabel = NSLocalizedString("Share", comment: "Share toolbar palette label")
        item.toolTip = NSLocalizedString("Share document", comment: "Share toolbar item tooltip")
        item.attach(self)
        return item
    }

    private func makePrintItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: .printDocument)
        item.label = DocumentAction.print.title
        item.paletteLabel = DocumentAction.print.title
        item.toolTip = NSLocalizedString("Print document", comment: "Print toolbar item tooltip")
        item.image = DocumentAction.print.image
        item.isBordered = true
        item.action = DocumentAction.print.action
        return item
    }

    private func makeExportPDFItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: .exportPDF)
        let label = NSLocalizedString(
            "Export PDF", comment: "Export as PDF toolbar item label")
        item.label = label
        item.paletteLabel = label
        item.toolTip = NSLocalizedString(
            "Export document as PDF", comment: "Export as PDF toolbar item tooltip")
        item.image = NSImage(systemSymbolName: "arrow.up.document",
                             accessibilityDescription: label)
        item.isBordered = true
        item.action = #selector(MainSplitViewController.exportMarkdownAsPDF(_:))
        return item
    }

    private func makeExportItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: .exportDocument)
        item.label = DocumentAction.export.title
        item.paletteLabel = DocumentAction.export.title
        item.toolTip = NSLocalizedString(
            "Export document", comment: "Export toolbar item tooltip")
        item.image = DocumentAction.export.image
        item.isBordered = true
        item.action = DocumentAction.export.action
        return item
    }

    private func makeCopyItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: .copyMarkdown)
        let copy = NSLocalizedString("Copy", comment: "Copy toolbar item label")
        item.label = copy
        item.paletteLabel = copy
        item.toolTip = NSLocalizedString("Copy Markdown source to clipboard", comment: "Copy toolbar item tooltip")
        item.image = copyIdleImage()
        item.isBordered = true
        item.target = self
        item.action = #selector(copyMarkdownAction(_:))
        copyItem = item
        return item
    }

    @objc private func copyMarkdownAction(_ sender: Any?) {
        guard let markdown = currentMarkdown, !markdown.isEmpty else {
            NSSound.beep()
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(markdown, forType: .string)
        flashCopyFeedback()
    }

    private static let copyFeedbackDuration: TimeInterval = 1.2

    private func flashCopyFeedback() {
        guard let item = copyItem else { return }
        copyFeedbackWork?.cancel()
        item.image = copyConfirmedImage()
        let work = DispatchWorkItem { [weak self] in
            self?.copyItem?.image = self?.copyIdleImage()
        }
        copyFeedbackWork = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + Self.copyFeedbackDuration, execute: work
        )
    }

    private func copyIdleImage() -> NSImage? {
        NSImage(systemSymbolName: "document.on.document",
                accessibilityDescription: NSLocalizedString("Copy", comment: "Copy toolbar image"))
    }

    private func copyConfirmedImage() -> NSImage? {
        NSImage(systemSymbolName: "checkmark",
                accessibilityDescription: NSLocalizedString("Copied", comment: "Copy confirmation image"))
    }

    private func makeZoomItem() -> NSToolbarItemGroup {
        let zoomOut = NSLocalizedString("Zoom Out", comment: "Zoom toolbar button")
        let zoomIn = NSLocalizedString("Zoom In", comment: "Zoom toolbar button")
        let zoom = NSLocalizedString("Zoom", comment: "Zoom toolbar item label")
        let smaller = NSImage(systemSymbolName: "textformat.size.smaller",
                              accessibilityDescription: zoomOut) ?? NSImage()
        let larger = NSImage(systemSymbolName: "textformat.size.larger",
                             accessibilityDescription: zoomIn) ?? NSImage()
        let group = NSToolbarItemGroup(
            itemIdentifier: .zoom,
            images: [smaller, larger],
            selectionMode: .momentary,
            labels: [zoomOut, zoomIn],
            target: self,
            action: #selector(zoomSegmentAction(_:))
        )
        group.label = zoom
        group.paletteLabel = zoom
        group.toolTip = zoom
        for (subitem, tooltip) in zip(group.subitems, [zoomOut, zoomIn]) {
            subitem.toolTip = tooltip
        }
        // .expanded keeps the two-segment "A A" pair visible like Books / Reader,
        // instead of collapsing into a single button + menu when space is tight.
        group.controlRepresentation = .expanded
        if let segmented = group.view as? NSSegmentedControl {
            segmented.setToolTip(zoomOut, forSegment: 0)
            segmented.setToolTip(zoomIn, forSegment: 1)
        }
        return group
    }

    @objc private func zoomSegmentAction(_ sender: NSToolbarItemGroup) {
        guard let split = documentWindow.contentViewController as? MainSplitViewController else { return }
        switch sender.selectedIndex {
        case 0: split.zoomOutDocument(sender)
        case 1: split.zoomInDocument(sender)
        default: break
        }
    }

    /// The "aA" button that replaced the zoom pair in the default set. It
    /// opens a popover with text size, appearance, and the theme preset
    /// gallery; Customize inside it leads to the Appearance settings pane.
    /// A plain NSButton for the same reason as makeToggleButtonItem: on
    /// macOS 26 it shares glass with its neighbors.
    private func makeThemesAndSettingsItem() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: .themesAndSettings)
        let label = NSLocalizedString("Themes & Settings",
                                      comment: "Themes & Settings toolbar item label")
        let image = NSImage(systemSymbolName: "textformat.size",
                            accessibilityDescription: label) ?? NSImage()
        let button = NSButton(image: image, target: self,
                              action: #selector(showThemesPopover(_:)))
        button.setButtonType(.momentaryPushIn)
        button.isBordered = true
        button.toolTip = NSLocalizedString("Text size, appearance, and themes",
                                           comment: "Themes & Settings toolbar item tooltip")
        item.view = button
        item.label = label
        item.paletteLabel = label
        item.toolTip = button.toolTip
        return item
    }

    @objc private func showThemesPopover(_ sender: NSButton) {
        if let popover = themesPopover, popover.isShown {
            popover.close()
            return
        }
        let host = NSHostingController(rootView: ThemesPopoverView(
            decreaseTextSize: { [weak self] in
                (self?.documentWindow.contentViewController as? MainSplitViewController)?
                    .zoomOutDocument(nil)
            },
            increaseTextSize: { [weak self] in
                (self?.documentWindow.contentViewController as? MainSplitViewController)?
                    .zoomInDocument(nil)
            },
            currentZoom: { [weak self] in
                (self?.documentWindow.contentViewController as? MainSplitViewController)?
                    .documentPageZoom ?? 1.0
            },
            openCustomize: { [weak self] in
                self?.themesPopover?.close()
                guard let window = self?.documentWindow else { return }
                // Presented after the popover has actually gone: closing it is
                // not synchronous, and a sheet raised while the popover's
                // window still holds key arrives inactive.
                DispatchQueue.main.async { CustomizeThemeSheet.present(on: window) }
            }
        ))
        host.sizingOptions = .preferredContentSize
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = host
        popover.delegate = self
        themesPopover = popover
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
        themesPopoverEscapeMonitor.start { [weak self] in
            guard let popover = self?.themesPopover, popover.isShown else { return false }
            popover.close()
            return true
        }
    }

    /// However the popover went away — Escape, an outside click, the toolbar
    /// button again, or Customize — the key monitor goes with it.
    func popoverDidClose(_ notification: Notification) {
        if let popover = notification.object as? NSPopover, popover !== themesPopover {
            // The popover of a link of the formatting bar.
            if formattingPopover === popover { formattingPopover = nil }
            mainSplit?.formattingEditor?.formattingControlClosed()
            return
        }
        themesPopoverEscapeMonitor.stop()
        // Dropped rather than kept for reuse: holding it retains the hosting
        // controller and the whole card gallery for the window's lifetime,
        // and the next press builds a fresh one anyway.
        themesPopover = nil
    }


    /// One-time swap for toolbars restored from an autosaved configuration
    /// that predates the Themes & Settings item: the zoom pair gives its
    /// place to the popover button. Guarded by a defaults flag so a user
    /// who rearranges things in Customize Toolbar afterwards keeps their
    /// layout on the next launch.
    private static let didReplaceZoomItemKey = "Toolbar.DidReplaceZoomWithThemesAndSettings"

    func replaceZoomToolbarItemIfNeeded(in toolbar: NSToolbar) {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.didReplaceZoomItemKey) else { return }
        defaults.set(true, forKey: Self.didReplaceZoomItemKey)
        guard !toolbar.items.contains(where: { $0.itemIdentifier == .themesAndSettings }),
              let zoomIndex = toolbar.items.firstIndex(where: { $0.itemIdentifier == .zoom })
        else { return }
        toolbar.removeItem(at: zoomIndex)
        toolbar.insertItem(withItemIdentifier: .themesAndSettings, at: zoomIndex)
    }

    private func inspectorImage() -> NSImage {
        let image = NSImage(systemSymbolName: "info",
                            accessibilityDescription: NSLocalizedString("Inspector", comment: "Inspector toolbar image")) ?? NSImage()
        image.isTemplate = true
        return image
    }

    @objc private func toggleInspectorAction(_ sender: Any) {
        let isVisible = (documentWindow.contentViewController as? MainSplitViewController)?
            .toggleInspector() ?? false
        setInspectorToggleSelected(isVisible)
    }

    private func refreshInspectorToggleItem() {
        let isVisible = (documentWindow.contentViewController as? MainSplitViewController)?
            .isInspectorVisible ?? false
        setInspectorToggleSelected(isVisible)
    }

    private func setInspectorToggleSelected(_ isSelected: Bool) {
        isInspectorToggleSelected = isSelected
        inspectorButton?.state = isSelected ? .on : .off
    }

    func items(for pickerToolbarItem: NSSharingServicePickerToolbarItem) -> [Any] {
        guard let currentMarkdown else { return [] }
        // The item sets itself up: the plain text is enough for that. The
        // header, with its word count, is for the popover.
        guard (pickerToolbarItem as? ShareToolbarItem)?.isAttaching != true else { return [currentMarkdown] }
        let title = currentFileURL?.lastPathComponent ?? documentWindow.title
        return [SharePreviewItem.make(markdown: currentMarkdown, title: title, fileURL: currentFileURL)]
    }

    /// Export and Print sit in their own section above the system services,
    /// the way Safari puts Open in Safari and Print above Copy. They send the
    /// same actions as the toolbar buttons, down the same responder chain.
    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker,
                              sharingServicesForItems items: [Any],
                              proposedSharingServices proposedServices: [NSSharingService]) -> [NSSharingService] {
        let services = [DocumentAction.export, .print].map { action in
            NSSharingService(title: action.title, image: action.image ?? NSImage(),
                             alternateImage: nil) { [weak self] in
                NSApp.sendAction(action.action, to: nil, from: self)
            }
        }
        // The share-link row ends the section, right above the system's Copy,
        // which sits in its own section that apps cannot add rows to.
        return services + shareLinkServices() + proposedServices
    }
}

/// The system's share item validates itself by asking its delegate for the
/// items to share, and the toolbar validates its items again and again
/// while events come in (about four times a second during a scroll). Making
/// the items counts the words of the document for the popover's header, so
/// on a 1 MB document that held the main thread half of the time. This item
/// only asks if there is something to share; the items are made when the
/// reader opens the popover.
private final class ShareToolbarItem: NSSharingServicePickerToolbarItem {
    var hasItems: () -> Bool = { false }
    /// True while the item gets its delegate. It asks the new delegate for
    /// the items at once, while the toolbar is built.
    private(set) var isAttaching = false

    func attach(_ delegate: any NSSharingServicePickerToolbarItemDelegate) {
        isAttaching = true
        self.delegate = delegate
        isAttaching = false
    }

    override func validate() {
        isEnabled = hasItems()
    }
}

/// The label, symbol and action shared by a toolbar button and its row in the
/// share popover.
private enum DocumentAction {
    case export, print

    var title: String {
        switch self {
        case .export: NSLocalizedString("Export", comment: "Export toolbar item label")
        case .print: NSLocalizedString("Print", comment: "Print toolbar item label")
        }
    }

    var image: NSImage? {
        let symbol = switch self {
        case .export: "document.badge.arrow.up"
        case .print: "printer"
        }
        return NSImage(systemSymbolName: symbol, accessibilityDescription: title)
    }

    var action: Selector {
        switch self {
        case .export: #selector(MainSplitViewController.exportMarkdownDocument(_:))
        case .print: #selector(MainSplitViewController.printMarkdown(_:))
        }
    }
}
