import SwiftUI
import UIKit

final class DocumentViewController: UIViewController {
    private let pageView = PageView()
    private var fileURL: URL?

    private lazy var outlineItem: UIBarButtonItem = UIBarButtonItem(
        title: String(localized: "Table of Contents"), image: UIImage(systemName: "list.bullet.indent"),
        primaryAction: UIAction { [weak self] _ in self?.showOutline(from: self?.outlineItem) })
    private lazy var backItem = UIBarButtonItem(
        title: String(localized: "Documents"), image: UIImage(systemName: "chevron.backward"), menu: samplesMenu())
    private lazy var moreItem = UIBarButtonItem(
        title: String(localized: "More"), image: UIImage(systemName: "ellipsis"),
        menu: UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] in $0(self?.moreActions ?? []) }]))
    private lazy var editItem = UIBarButtonItem(
        title: String(localized: "Edit"), image: UIImage(systemName: "highlighter"),
        primaryAction: UIAction { [weak self] _ in self?.setEditing(true, animated: true) })
    private lazy var doneItem = UIBarButtonItem(
        systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.setEditing(false, animated: true) })
    private lazy var infoItem: UIBarButtonItem = UIBarButtonItem(
        title: String(localized: "Info"), image: UIImage(systemName: "info"),
        primaryAction: UIAction { [weak self] _ in self?.showInfo(from: self?.infoItem) })
    private lazy var shareItem = UIBarButtonItem(
        title: String(localized: "Share"), image: UIImage(systemName: "square.and.arrow.up"),
        primaryAction: UIAction { [weak self] _ in self?.share() })
    private lazy var editingShareItem = UIBarButtonItem(
        title: String(localized: "Share"), image: UIImage(systemName: "square.and.arrow.up"),
        primaryAction: UIAction { [weak self] _ in self?.share() })
    private lazy var undoItem = UIBarButtonItem(
        title: String(localized: "Undo"), image: UIImage(systemName: "arrow.uturn.backward"),
        primaryAction: UIAction { [weak self] _ in self?.pageView.undo() })
    private lazy var formatBar = FormatBar(page: pageView)
    private lazy var findItem = UIBarButtonItem(
        title: String(localized: "Find"), image: UIImage(systemName: "magnifyingglass"))

    override func loadView() { view = pageView }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.leftBarButtonItem = backItem
        updateBar()
        pageView.editingBar = formatBar
        pageView.caretDidChange = { [weak self] in self?.updateEditingItems() }
        formatBar.editLink = { [weak self] in self?.editLink() }
        toolbarItems = [outlineItem, editItem, .flexibleSpace(), infoItem, shareItem, findItem]
        findItem.isEnabled = false

        let name = UserDefaults.standard.string(forKey: "sample") ?? "full"
        if let url = samples.first(where: { $0.deletingPathExtension().lastPathComponent == name }) ?? samples.first { show(url) }
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        navigationController?.setToolbarHidden(false, animated: false)
    }

    override func setEditing(_ editing: Bool, animated: Bool) {
        super.setEditing(editing, animated: animated)
        updateBar()
        navigationController?.setToolbarHidden(editing, animated: animated)
        if editing { pageView.beginEditing() } else { pageView.endEditing() }
        outlineItem.isEnabled = !pageView.headings.isEmpty
    }

    private func updateBar() {
        navigationItem.rightBarButtonItems = isEditing ? [doneItem, .fixedSpace(0), moreItem, editingShareItem, .fixedSpace(0), undoItem] : [moreItem]
        updateEditingItems()
        navigationItem.titleView = isEditing ? UIView() : nil
        navigationItem.titleMenuProvider = isEditing ? nil : { [weak self] suggested in
            UIMenu(children: suggested + (self?.titleActions ?? []))
        }
    }

    private func updateEditingItems() {
        guard isEditing else { return }
        formatBar.update()
        let isHidden = !pageView.coreUndoManager.canUndo
        if undoItem.isHidden != isHidden { undoItem.isHidden = isHidden }
    }

    private var moreActions: [UIMenuElement] {
        func action(_ title: String, _ symbol: String, isEnabled: Bool = true, isOn: Bool = false, run: @escaping (DocumentViewController) -> Void) -> UIAction {
            UIAction(title: title, image: UIImage(systemName: symbol), attributes: isEnabled ? [] : .disabled, state: isOn ? .on : .off) { [weak self] _ in
                if let self { run(self) }
            }
        }
        let document = [
            action(String(localized: "Edit"), "highlighter", isOn: isEditing) { $0.setEditing(!$0.isEditing, animated: true) },
            action(String(localized: "Info"), "info") { $0.showInfo(from: $0.moreItem) },
            action(String(localized: "Share"), "square.and.arrow.up") { $0.share(from: $0.moreItem) },
            action(String(localized: "Search"), "magnifyingglass", isEnabled: false) { _ in },
        ]
        let history = [
            action(String(localized: "Undo"), "arrow.uturn.backward", isEnabled: isEditing && pageView.coreUndoManager.canUndo) { $0.pageView.undo() },
            action(String(localized: "Redo"), "arrow.uturn.forward", isEnabled: isEditing && pageView.coreUndoManager.canRedo) { $0.pageView.redo() },
        ]
        let outline = action(String(localized: "Table of Contents"), "list.bullet.indent", isEnabled: !pageView.headings.isEmpty) { $0.showOutline(from: $0.moreItem) }
        return [
            UIMenu(options: .displayInline, children: document),
            UIMenu(options: .displayInline, children: history),
            UIMenu(options: .displayInline, children: [outline]),
        ]
    }

    private var titleActions: [UIAction] {
        [UIAction(title: String(localized: "Share"), image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in self?.share() }]
    }

    private var samples: [URL] {
        [nil, "samples"].flatMap { Bundle.main.urls(forResourcesWithExtension: "md", subdirectory: $0) ?? [] }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func samplesMenu() -> UIMenu {
        UIMenu(title: String(localized: "Samples"), children: samples.map { url in
            UIAction(title: url.deletingPathExtension().lastPathComponent) { [weak self] _ in self?.show(url) }
        })
    }

    private func show(_ url: URL) {
        guard let markdown = try? Data(contentsOf: url) else { return }
        setEditing(false, animated: false)
        fileURL = url
        navigationItem.title = url.lastPathComponent
        pageView.open(markdown)
        outlineItem.isEnabled = pageView.hasHeadings
    }

    private func share(from item: UIBarButtonItem? = nil) {
        guard let fileURL else { return }
        let copy = FileManager.default.temporaryDirectory.appending(path: fileURL.lastPathComponent)
        do {
            try Data(pageView.source.utf8).write(to: copy, options: .atomic)
        } catch {
            present(UIAlertController(error: error), animated: true)
            return
        }
        let controller = UIActivityViewController(activityItems: [copy], applicationActivities: nil)
        controller.popoverPresentationController?.sourceItem = item ?? (isEditing ? editingShareItem : shareItem)
        present(controller, animated: true)
    }

    private func editLink() {
        guard let selection = pageView.linkSelection else { return }
        let alert = UIAlertController(title: String(localized: "Add Link"), message: nil, preferredStyle: .alert)
        alert.addTextField {
            $0.placeholder = String(localized: "Text")
            $0.text = selection.text
        }
        alert.addTextField {
            $0.placeholder = "https://"
            $0.keyboardType = .URL
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: String(localized: "Add"), style: .default) { [weak self, weak alert] _ in
            guard let fields = alert?.textFields, let text = fields[0].text, let target = fields[1].text, !target.isEmpty else { return }
            self?.pageView.insertLink(text: text, target: target, in: selection.range)
        })
        present(alert, animated: true)
    }

    private func showOutline(from item: UIBarButtonItem?) {
        let outline = OutlineViewController(headings: pageView.headings, current: pageView.currentHeading) { [weak self] index in
            self?.pageView.scroll(toHeading: index)
        }
        presentPanel(UINavigationController(rootViewController: outline), from: item)
    }

    private func showInfo(from item: UIBarButtonItem?) {
        guard let fileURL else { return }
        presentPanel(UIHostingController(rootView: DocumentInfoView(url: fileURL, markdown: pageView.source)), from: item)
    }

    private func presentPanel(_ controller: UIViewController, from item: UIBarButtonItem?) {
        controller.modalPresentationStyle = .popover
        controller.preferredContentSize = CGSize(width: 340, height: 520)
        controller.popoverPresentationController?.sourceItem = item
        controller.popoverPresentationController?.adaptiveSheetPresentationController.detents = [.medium(), .large()]
        present(controller, animated: true)
    }
}

private extension UIAlertController {
    convenience init(error: Error) {
        self.init(title: error.localizedDescription, message: nil, preferredStyle: .alert)
        addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
    }
}
