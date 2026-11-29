//
//  DocumentWindowController+Find.swift
//  md-preview
//
//  The search toolbar item and the find bar.
//

import Cocoa

extension DocumentWindowController {
    func makeSearchItem() -> NSToolbarItem {
        let item = NSSearchToolbarItem(itemIdentifier: .search)
        let searchInDocument = NSLocalizedString(
            "Search in Document",
            comment: "Toolbar search field tooltip and placeholder"
        )
        item.label = NSLocalizedString("Search", comment: "Toolbar search item label")
        item.toolTip = searchInDocument
        item.preferredWidthForSearchField = 320
        item.searchField.placeholderString = searchInDocument
        item.searchField.sendsSearchStringImmediately = true
        item.searchField.target = self
        item.searchField.action = #selector(searchFieldDidChange(_:))
        item.searchField.delegate = self
        searchField = item.searchField
        return item
    }

    @objc private func searchFieldDidChange(_ sender: NSSearchField) {
        // Coalesce per-keystroke finds — running the full DOM rewrite + JS
        // round-trip on every char is the dominant stall source on big docs.
        // Empty queries (e.g. user cleared the field) bypass the debounce so
        // the highlight teardown happens immediately.
        let query = sender.stringValue
        guard query != lastFindQuery else { return }
        lastFindQuery = query
        pendingFindWork?.cancel()
        if query.isEmpty {
            pendingFindWork = nil
            runFind(query: query)
            return
        }
        let work = DispatchWorkItem { [weak self] in
            self?.runFind(query: query)
        }
        pendingFindWork = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + Self.findDebounceDelay, execute: work
        )
    }

    private func runFind(query: String, backwards: Bool = false) {
        // Explicit nav (Enter / prev / next / mode change) flushes any pending
        // debounce so the user navigates the freshest results.
        pendingFindWork?.cancel()
        pendingFindWork = nil
        lastFindQuery = query
        (documentWindow.contentViewController as? MainSplitViewController)?
            .find(query, backwards: backwards, mode: searchMode) { [weak self] result in
                self?.applyFindResult(result, query: query)
            }
    }

    func control(_ control: NSControl,
                 textView: NSTextView,
                 doCommandBy commandSelector: Selector) -> Bool {
        guard control === searchField,
              commandSelector == #selector(NSResponder.insertNewline(_:)) else {
            return false
        }
        let backwards = NSEvent.modifierFlags.contains(.shift)
        findFromToolbar(backwards: backwards)
        return true
    }

    private func applyFindResult(_ result: FindResult, query: String) {
        if query.isEmpty {
            setFindBarVisible(false)
            return
        }
        installFindBar()
        findBar?.update(matchCount: result.total, currentIndex: result.index)
        setFindBarVisible(true)
    }

    private func setFindBarVisible(_ visible: Bool) {
        guard let overlay = findBarOverlay, overlay.isHidden == visible else { return }
        overlay.isHidden = !visible
        // The editor pads its page below every visible overlay.
        mainSplit?.findOverlayVisibilityChanged()
        updateFindBarSeparator()
    }

    /// The line under the find bar. On macOS 27, WebKit supplies it over
    /// the web page, also with the page at its top. Over the native page
    /// the system has only its effect for text that scrolled under the
    /// bar, and no public call asks for a line there (the hard edge style
    /// of the accessory and the window's separator style were tried: none
    /// shows with the page at its top). So the bar's own hairline, the
    /// one that macOS 26 has, shows over the native page.
    func updateFindBarSeparator() {
        guard #available(macOS 27.0, *) else { return }
        let overNativePage = findBarOverlay?.isHidden == false && mainSplit?.isShowingNativePage == true
        findBarHairline?.isHidden = !overNativePage
    }

    /// A content overlay like the formatting bar, not a titlebar accessory:
    /// AppKit pins the native tab bar below every accessory, so an
    /// accessory find bar sat above the tabs and shoved them down on every
    /// appearance. The overlay never reflows the layout — see
    /// DocumentWindowController.editBar.
    /// Built on the first search, not at window setup: the bar is hidden
    /// until then and cost ~20 ms on the launch path.
    func installFindBar() {
        guard findBar == nil else { return }
        let bar = FindBar(
            frame: NSRect(x: 0, y: 0, width: 600, height: FindBar.preferredHeight)
        )
        bar.onPrevious = { [weak self] in self?.findFromToolbar(backwards: true) }
        bar.onNext = { [weak self] in self?.findFromToolbar(backwards: false) }
        bar.onDone = { [weak self] in self?.dismissFindBar() }
        bar.onModeChanged = { [weak self] mode in self?.searchModeDidChange(mode) }
        self.findBar = bar

        let container = EditAccessoryContainerView()
        // The find bar shows over the preview, whose backdrop follows the
        // window background, not the editor color.
        bar.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(bar)
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            bar.topAnchor.constraint(equalTo: container.topAnchor),
            bar.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            bar.heightAnchor.constraint(equalToConstant: FindBar.preferredHeight),
        ])
        // macOS 27 supplies the native header edge over the web page, in
        // read and edit modes; the hairline shows there only over the
        // native page (`updateFindBarSeparator`).
        let hairline = NSBox()
        hairline.boxType = .separator
        hairline.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(hairline)
        NSLayoutConstraint.activate([
            hairline.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        if #available(macOS 27.0, *) {
            // Right under the bar, where the system has its line for text
            // that scrolled under it: the two are one line then.
            hairline.topAnchor.constraint(equalTo: container.bottomAnchor).isActive = true
            hairline.isHidden = true
            findBarHairline = hairline
        } else {
            hairline.bottomAnchor.constraint(equalTo: container.bottomAnchor).isActive = true
        }
        container.isHidden = true
        mainSplit?.installFindOverlay(container)
        findBarOverlay = container
    }

    private func dismissFindBar() {
        searchField?.stringValue = ""
        if let editor = searchField?.currentEditor(),
           documentWindow.firstResponder === editor {
            documentWindow.makeFirstResponder(nil)
        }
        runFind(query: "")
    }

    @IBAction func performFindPanelAction(_ sender: Any?) {
        handleFindAction(sender)
    }

    @IBAction override func performTextFinderAction(_ sender: Any?) {
        handleFindAction(sender)
    }

    func handleFindAction(_ sender: Any?) {
        let tag = (sender as? NSValidatedUserInterfaceItem)?.tag ?? 1
        switch tag {
        case NSTextFinder.Action.nextMatch.rawValue:
            findFromToolbar(backwards: false)
        case NSTextFinder.Action.previousMatch.rawValue:
            findFromToolbar(backwards: true)
        default:
            focusToolbarSearch()
        }
    }

    private func findFromToolbar(backwards: Bool) {
        let query = searchField?.stringValue
            ?? NSPasteboard(name: .find).string(forType: .string)
            ?? ""
        guard !query.isEmpty else {
            focusToolbarSearch()
            return
        }
        runFind(query: query, backwards: backwards)
    }

    private func searchModeDidChange(_ mode: SearchMode) {
        guard mode != searchMode else { return }
        searchMode = mode
        guard findBarOverlay?.isHidden == false,
              let query = searchField?.stringValue, !query.isEmpty else { return }
        runFind(query: query)
    }

    private func focusToolbarSearch() {
        guard let searchField else { return }
        documentWindow.makeFirstResponder(searchField)
        searchField.selectText(nil)
    }
}
