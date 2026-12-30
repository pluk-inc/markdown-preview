import UIKit

final class DocumentViewController: UIViewController {
    private let pageView = PageView()
    private var fileURL: URL?

    private lazy var outlineItem = UIBarButtonItem(
        title: String(localized: "Table of Contents"), image: UIImage(systemName: "sidebar.leading"),
        primaryAction: UIAction { [weak self] _ in self?.showOutline() })
    private lazy var backItem = UIBarButtonItem(
        title: String(localized: "Documents"), image: UIImage(systemName: "chevron.backward"))
    private lazy var moreItem = UIBarButtonItem(
        title: String(localized: "More"), image: UIImage(systemName: "ellipsis"), menu: samplesMenu())
    private lazy var editItem = UIBarButtonItem(
        title: String(localized: "Edit"), image: UIImage(systemName: "square.and.pencil"))
    private lazy var shareItem = UIBarButtonItem(
        title: String(localized: "Share"), image: UIImage(systemName: "square.and.arrow.up"),
        primaryAction: UIAction { [weak self] _ in self?.share() })
    private lazy var findItem = UIBarButtonItem(
        title: String(localized: "Find"), image: UIImage(systemName: "magnifyingglass"))

    override func loadView() { view = pageView }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.leftBarButtonItems = [outlineItem, .fixedSpace(0), backItem]
        navigationItem.rightBarButtonItem = moreItem
        navigationItem.titleMenuProvider = { [weak self] suggested in
            UIMenu(children: suggested + (self?.titleActions ?? []))
        }
        toolbarItems = [editItem, .flexibleSpace(), shareItem, findItem]
        for item in [backItem, editItem, findItem] { item.isEnabled = false }

        let name = UserDefaults.standard.string(forKey: "sample") ?? "full"
        if let url = samples.first(where: { $0.deletingPathExtension().lastPathComponent == name }) ?? samples.first { show(url) }
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        navigationController?.setToolbarHidden(false, animated: false)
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
        fileURL = url
        navigationItem.title = url.deletingPathExtension().lastPathComponent
        pageView.open(markdown)
        outlineItem.isEnabled = !pageView.headings.isEmpty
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
        let navigation = UINavigationController(rootViewController: outline)
        navigation.modalPresentationStyle = .popover
        navigation.preferredContentSize = CGSize(width: 340, height: 520)
        navigation.popoverPresentationController?.sourceItem = outlineItem
        navigation.popoverPresentationController?.adaptiveSheetPresentationController.detents = [.medium(), .large()]
        present(navigation, animated: true)
    }
}
