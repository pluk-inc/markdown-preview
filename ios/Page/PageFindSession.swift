import MDCore
import UIKit

final class PageFindSession: UIFindSession {
    private weak var page: PageView?
    private let core: UnsafeMutableRawPointer
    private var query = ""
    private var findsWordStart = false
    private var isAtFirst = false
    private var index = 0
    private var total = 0

    init(page: PageView) {
        self.page = page
        core = page.core
        super.init()
        searchResultDisplayStyle = .currentAndTotal
    }

    override var resultCount: Int { total }
    override var highlightedResultIndex: Int { index > 0 ? index - 1 : NSNotFound }
    override var supportsReplacement: Bool { false }

    override func performSearch(query: String, options: UITextSearchOptions?) {
        guard query != self.query else { return }
        self.query = query
        find()
        isAtFirst = total > 0
    }

    override func highlightNextResult(in direction: UITextStorageDirection) {
        defer { isAtFirst = false }
        if !isAtFirst || direction == .backward { find(backwards: direction == .backward) }
    }

    override func invalidateFoundResults() {
        query = ""
        find()
    }

    func updateCount() { mdcore_find_count(core, &index, &total) }

    func options() -> UIMenu {
        UIMenu(children: [(String(localized: "Contains"), false), (String(localized: "Begins With"), true)].map { title, wordStart in
            UIAction(title: title, state: findsWordStart == wordStart ? .on : .off) { [weak self] _ in
                guard let self, findsWordStart != wordStart else { return }
                findsWordStart = wordStart
                find()
            }
        })
    }

    private func find(backwards: Bool = false) {
        guard let page else { return }
        var top = 0.0, height = 0.0
        let isFound = query.withCString {
            mdcore_find(core, $0, query.utf8.count, findsWordStart, backwards, !UIAccessibility.isReduceMotionEnabled,
                        &index, &total, &top, &height)
        }
        page.finder.updateResultCount()
        page.pageDidChange()
        if isFound { page.reveal(top: top, height: height) }
    }
}

extension PageView: UIFindInteractionDelegate {
    func findInteraction(_ interaction: UIFindInteraction, sessionFor view: UIView) -> UIFindSession? {
        guard hasDocument else { return nil }
        let session = PageFindSession(page: self)
        interaction.optionsMenuProvider = { [weak session] _ in session?.options() }
        return session
    }

    func findInteraction(_ interaction: UIFindInteraction, didEnd session: UIFindSession) {
        if isEditing { becomeFirstResponder() }
    }

    override func find(_ sender: Any?) { finder.presentFindNavigator(showingReplace: false) }
    override func findNext(_ sender: Any?) { finder.findNext() }
    override func findPrevious(_ sender: Any?) { finder.findPrevious() }

    func updateFindCount() {
        guard let session = finder.activeFindSession as? PageFindSession else { return }
        session.updateCount()
        finder.updateResultCount()
    }
}
