import SwiftUI
import UIKit

final class DocumentViewController: UIViewController {
    private let pageView = PageView()
    private var fileURL: URL?

    private lazy var outlineItem = UIBarButtonItem(
        title: String(localized: "Table of Contents"), image: UIImage(systemName: "list.bullet.indent"),
        primaryAction: UIAction { [weak self] _ in self?.showOutline() })
    private lazy var backItem = UIBarButtonItem(
        title: String(localized: "Documents"), image: UIImage(systemName: "chevron.backward"))
    private lazy var moreItem = UIBarButtonItem(
        title: String(localized: "More"), image: UIImage(systemName: "ellipsis"), menu: samplesMenu())
    private lazy var editItem = UIBarButtonItem(
        title: String(localized: "Edit"), image: UIImage(systemName: "pencil"),
        primaryAction: UIAction { [weak self] _ in self?.setEditing(true, animated: true) })
    private lazy var doneItem = UIBarButtonItem(
        systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.setEditing(false, animated: true) })
    private lazy var infoItem = UIBarButtonItem(
        title: String(localized: "Info"), image: UIImage(systemName: "info"),
        primaryAction: UIAction { [weak self] _ in self?.showInfo() })
    private lazy var shareItem = UIBarButtonItem(
        title: String(localized: "Share"), image: UIImage(systemName: "square.and.arrow.up"),
        primaryAction: UIAction { [weak self] _ in self?.share() })
    private lazy var findItem = UIBarButtonItem(
        title: String(localized: "Find"), image: UIImage(systemName: "magnifyingglass"))

    override func loadView() { view = pageView }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.leftBarButtonItem = backItem
        updateBar()
        navigationItem.titleMenuProvider = { [weak self] suggested in
            UIMenu(children: suggested + (self?.titleActions ?? []))
        }
        toolbarItems = [outlineItem, editItem, .flexibleSpace(), infoItem, shareItem, findItem]
        for item in [backItem, findItem] { item.isEnabled = false }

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
        navigationItem.rightBarButtonItems = isEditing ? [doneItem] : [moreItem]
    }

    private var titleActions: [UIAction] {
        [UIAction(title: String(localized: "Share"), image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in self?.share() }]
    }

    private var samples: [URL] {
        (Bundle.main.urls(forResourcesWithExtension: "md", subdirectory: "samples") ?? [])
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
        navigationItem.title = url.deletingPathExtension().lastPathComponent
        pageView.open(markdown)
        outlineItem.isEnabled = pageView.hasHeadings
    }

    private func share() {
        guard let fileURL else { return }
        let controller = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
        controller.popoverPresentationController?.sourceItem = shareItem
        present(controller, animated: true)
    }

    private func showOutline() {
        let outline = OutlineViewController(headings: pageView.headings, current: pageView.currentHeading) { [weak self] index in
            self?.pageView.scroll(toHeading: index)
        }
        presentPanel(UINavigationController(rootViewController: outline), from: outlineItem)
    }

    private func showInfo() {
        guard let fileURL else { return }
        presentPanel(UIHostingController(rootView: DocumentInfoView(url: fileURL, markdown: pageView.source)), from: infoItem)
    }

    private func presentPanel(_ controller: UIViewController, from item: UIBarButtonItem) {
        controller.modalPresentationStyle = .popover
        controller.preferredContentSize = CGSize(width: 340, height: 520)
        controller.popoverPresentationController?.sourceItem = item
        controller.popoverPresentationController?.adaptiveSheetPresentationController.detents = [.medium(), .large()]
        present(controller, animated: true)
    }
}
