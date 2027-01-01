import MDCore
import UIKit

final class PageFindSession: UIFindSession {
    private weak var page: PageView?
    private var query = ""
    private var isAtFirst = false
    var match: (top: CGFloat, height: CGFloat)?

    init(page: PageView) {
        self.page = page
        super.init()
        searchResultDisplayStyle = .currentAndTotal
    }

    private var count: (index: Int, total: Int) {
        var index = 0, total = 0
        if let page { mdcore_find_count(page.core, &index, &total) }
        return (index, total)
    }

    override var resultCount: Int { count.total }
    override var highlightedResultIndex: Int { count.index > 0 ? count.index - 1 : NSNotFound }
    override var supportsReplacement: Bool { false }

    override func performSearch(query: String, options: UITextSearchOptions?) {
        guard query != self.query else { return }
        self.query = query
        find()
        isAtFirst = resultCount > 0
    }

    override func highlightNextResult(in direction: UITextStorageDirection) {
        defer { isAtFirst = false }
        if !isAtFirst || direction == .backward { find(backwards: direction == .backward) }
    }

    override func invalidateFoundResults() {
        query = ""
        find()
    }

    func find(backwards: Bool = false) {
        guard let page else { return }
        var index = 0, total = 0, top = 0.0, height = 0.0
        let isFound = query.withCString {
            mdcore_find(page.core, $0, query.utf8.count, page.findsWordStart, backwards, !UIAccessibility.isReduceMotionEnabled,
                        &index, &total, &top, &height)
        }
        match = isFound ? (top, height) : nil
        page.pageDidChange()
        if isFound { page.reveal(top: top, height: height) }
    }
}

extension PageView: UIFindInteractionDelegate {
    func findInteraction(_ interaction: UIFindInteraction, sessionFor view: UIView) -> UIFindSession? {
        hasDocument ? PageFindSession(page: self) : nil
    }

    func findInteraction(_ interaction: UIFindInteraction, didEnd session: UIFindSession) {
        if isEditing, !isCaretInView { changeSelection { placeCaretInView() }; caretDidMove() }
        if hasDocument { becomeFirstResponder() }
    }

    override func find(_ sender: Any?) {
        let show = { [finder] in finder.presentFindNavigator(showingReplace: false) }
        if let willFind { willFind(show) } else { show() }
    }

    override func findNext(_ sender: Any?) { finder.findNext() }
    override func findPrevious(_ sender: Any?) { finder.findPrevious() }

    func findOptions() -> UIMenu {
        UIMenu(children: [(String(localized: "Contains"), false), (String(localized: "Begins With"), true)].map { title, wordStart in
            UIAction(title: title, state: findsWordStart == wordStart ? .on : .off) { [weak self] _ in
                guard let self, findsWordStart != wordStart else { return }
                findsWordStart = wordStart
                (finder.activeFindSession as? PageFindSession)?.find()
            }
        })
    }
}
