import SwiftUI
import UIKit

final class DocumentViewController: UIViewController {
    private let pageView = PageView()
    private var fileURL: URL?

    private lazy var outlineItem = item(outlineAction())
    private lazy var backItem = UIBarButtonItem(
        title: String(localized: "Documents"), image: UIImage(systemName: "chevron.backward"), menu: samplesMenu())
    private lazy var moreItem = UIBarButtonItem(
        title: String(localized: "More"), image: UIImage(systemName: "ellipsis"),
        menu: UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] in $0(self?.moreActions ?? []) }]))
    private lazy var editItem = item(editAction())
    private lazy var doneItem = UIBarButtonItem(
        systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.setEditing(false, animated: true) })
    private lazy var infoItem = item(infoAction())
    private lazy var shareItem = item(shareAction())
    private lazy var editingShareItem = item(shareAction())
    private lazy var undoItem = item(undoAction())
    private lazy var formatBar = FormatBar(page: pageView)
    private lazy var findItem = item(findAction())

    override func loadView() { view = pageView }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.leftBarButtonItem = backItem
        updateBar()
        pageView.editingBar = formatBar
        pageView.caretDidChange = { [weak self] in self?.updateEditingItems() }
        formatBar.editLink = { [weak self] in self?.editLink() }
        toolbarItems = [outlineItem, editItem, .flexibleSpace(), infoItem, shareItem, findItem]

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
        outlineItem.isEnabled = pageView.hasHeadings
    }

    private func updateBar() {
        navigationItem.rightBarButtonItems = isEditing ? [doneItem, .fixedSpace(0), moreItem, editingShareItem, .fixedSpace(0), undoItem] : [moreItem]
        updateEditingItems()
        navigationItem.titleView = isEditing ? UIView() : nil
        navigationItem.titleMenuProvider = isEditing ? nil : { [weak self] suggested in
            UIMenu(children: suggested + (self.map { [$0.shareAction()] } ?? []))
        }
    }

    private func updateEditingItems() {
        guard isEditing else { return }
        formatBar.update()
        let isHidden = !pageView.coreUndoManager.canUndo
        if undoItem.isHidden != isHidden { undoItem.isHidden = isHidden }
    }

    private var moreActions: [UIMenuElement] {
        let history = pageView.coreUndoManager
        return [
            [editAction(isOn: isEditing), infoAction(), shareAction(), findAction()],
            [undoAction(isEnabled: isEditing && history.canUndo),
             action(String(localized: "Redo"), "arrow.uturn.forward", isEnabled: isEditing && history.canRedo) { page, _ in page.pageView.redo() }],
            [outlineAction(isEnabled: pageView.hasHeadings)],
        ].map { UIMenu(options: .displayInline, children: $0) }
    }

    private func action(_ title: String, _ symbol: String, isEnabled: Bool = true, isOn: Bool = false,
                        run: @escaping (DocumentViewController, UIBarButtonItem) -> Void) -> UIAction {
        UIAction(title: title, image: UIImage(systemName: symbol), attributes: isEnabled ? [] : .disabled, state: isOn ? .on : .off) { [weak self] action in
            if let self { run(self, action.sender as? UIBarButtonItem ?? moreItem) }
        }
    }

    private func item(_ action: UIAction) -> UIBarButtonItem {
        let item = UIBarButtonItem(primaryAction: action)
        item.isEnabled = !action.attributes.contains(.disabled)
        return item
    }

    private func outlineAction(isEnabled: Bool = true) -> UIAction {
        action(String(localized: "Table of Contents"), "list.bullet.indent", isEnabled: isEnabled) { $0.showOutline(from: $1) }
    }

    private func editAction(isOn: Bool = false) -> UIAction {
        action(String(localized: "Edit"), "highlighter", isOn: isOn) { page, _ in page.setEditing(!page.isEditing, animated: true) }
    }

    private func infoAction() -> UIAction { action(String(localized: "Info"), "info") { $0.showInfo(from: $1) } }

    private func shareAction() -> UIAction { action(String(localized: "Share"), "square.and.arrow.up") { $0.share(from: $1) } }

    private func undoAction(isEnabled: Bool = true) -> UIAction {
        action(String(localized: "Undo"), "arrow.uturn.backward", isEnabled: isEnabled) { page, _ in page.pageView.undo() }
    }

    private func findAction() -> UIAction { action(String(localized: "Search"), "magnifyingglass", isEnabled: false) { _, _ in } }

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

    private func share(from item: UIBarButtonItem) {
        guard let fileURL else { return }
        let copy = FileManager.default.temporaryDirectory.appending(path: fileURL.lastPathComponent)
        do {
            try Data(pageView.source.utf8).write(to: copy, options: .atomic)
        } catch {
            present(UIAlertController(error: error), animated: true)
            return
        }
        let controller = UIActivityViewController(activityItems: [copy], applicationActivities: nil)
        controller.popoverPresentationController?.sourceItem = item
        present(controller, animated: true)
    }

    private func editLink() {
        guard let selection = pageView.linkSelection else { return }
        askForLink(text: selection.text, target: "", in: selection.range)
    }

    private func askForLink(text: String, target: String, in range: SourceRange, message: String? = nil) {
        let alert = UIAlertController(title: String(localized: "Add Link"), message: message, preferredStyle: .alert)
        alert.addTextField {
            $0.placeholder = String(localized: "Text")
            $0.text = text
        }
        alert.addTextField {
            $0.placeholder = "https://"
            $0.text = target
            $0.keyboardType = .URL
            $0.autocapitalizationType = .none
            $0.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: String(localized: "Add"), style: .default) { [weak self, weak alert] _ in
            guard let fields = alert?.textFields, let text = fields[0].text,
                  let target = fields[1].text?.trimmingCharacters(in: .whitespacesAndNewlines), !target.isEmpty else { return }
            guard let self, !pageView.insertLink(text: text, target: target, in: range) else { return }
            askForLink(text: text, target: target, in: range, message: String(localized: "This text cannot have a link."))
        })
        present(alert, animated: true)
    }

    private func showOutline(from item: UIBarButtonItem) {
        let outline = OutlineViewController(headings: pageView.headings, current: pageView.currentHeading) { [weak self] index in
            self?.pageView.scroll(toHeading: index)
        }
        presentPanel(UINavigationController(rootViewController: outline), from: item)
    }

    private func showInfo(from item: UIBarButtonItem) {
        guard let fileURL else { return }
        presentPanel(UIHostingController(rootView: DocumentInfoView(url: fileURL, markdown: pageView.source)), from: item)
    }

    private func presentPanel(_ controller: UIViewController, from item: UIBarButtonItem) {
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
