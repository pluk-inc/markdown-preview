import QuickLook
import SwiftUI
import UIKit

final class DocumentViewController: UIDocumentViewController {
    private let pageView = PageView()
    private var opening: Task<Void, Never>?
    private var startsEditing = false
    private var pendingFragment: String?
    private var previewed: (file: URL, isCopy: Bool)?
    private let folderAccess = FolderAccess()
    private var missedFiles: [URL] = []
    private var exporting: Task<Void, Never>?
    private weak var shownDocument: MarkdownDocument?
    private var propertiesSource: (file: URL, date: Date?)?
    private let fileActions = FileActions()

    private(set) lazy var sidebar = OutlineViewController { [weak self] in
        guard let self else { return }
        pageView.scroll(toHeading: $0)
        if isNarrow { split?.hide(.primary) }
    }
    private var outlineUpdate: Task<Void, Never>?

    private lazy var moreItem = UIBarButtonItem(
        title: String(localized: "More"), image: UIImage(systemName: "ellipsis"),
        menu: UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] in $0(self?.moreActions ?? []) }]))
    private lazy var editItem = item(editAction())
    private lazy var doneItem = UIBarButtonItem(
        systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.setEditing(false, animated: true) })
    private lazy var infoItem = item(infoAction())
    private lazy var shareItem = shareBarItem()
    private lazy var editingShareItem = shareBarItem()
    private lazy var undoItem = item(undoAction())
    private lazy var formatBar = FormatBar(page: pageView)
    private lazy var findItem = item(findAction())
    private let formatModel = FormatPanelModel()
    private weak var formatPanel: UIViewController?

    override func viewDidLoad() {
        super.viewDidLoad()
        launchOptions.title = String(localized: "Markdown Preview")
        if #available(iOS 27, *) { launchOptions.subtitle = String(localized: "Choose a document to display and edit.") }
        let newDocument = LaunchOptions.createDocumentAction(withIntent: .default)
        newDocument.title = String(localized: "New Document")
        launchOptions.primaryAction = newDocument
        let browser = UIDocumentBrowserViewController(forOpening: nil)
        browser.delegate = self
        browser.shouldShowFileExtensions = true
        browser.allowsDocumentCreation = false
        let newItem = UIBarButtonItem(primaryAction: UIAction(image: UIImage(systemName: "square.and.pencil")) { [weak self] _ in self?.makeDocument() })
        newItem.accessibilityLabel = newDocument.title
        let isRightToLeft = UIApplication.shared.userInterfaceLayoutDirection == .rightToLeft
        newItem.imageInsets = UIEdgeInsets(top: 0, left: isRightToLeft ? 6 : -2, bottom: 0, right: isRightToLeft ? -4 : 4)
        browser.additionalTrailingNavigationBarButtonItems = [.fixedSpace(1), newItem]
        launchOptions.browserViewController = browser
        pageView.frame = view.bounds
        pageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.insertSubview(pageView, at: 0)
        setContentScrollView(pageView)
        pageView.editingBar = formatBar
        if #available(iOS 27.1, *) {
            undoItem.axisBehavior = .horizontalOnly
            registerForTraitChanges(UITraitCollection.systemTraitsAffectingVerticalBarEdge) { (page: DocumentViewController, _: UITraitCollection) in
                page.updateBar(animated: false)
            }
        }
        pageView.caretDidChange = { [weak self] in self?.updateEditingItems() }
        pageView.pageDidUpdate = { [weak self] in self?.updateOutlineSoon() }
        pageView.linkTapped = { [weak self] in self?.follow($0) }
        pageView.pictureTapped = { [weak self] file, isCopy in
            if isCopy { self?.preview(file, isCopy: true) } else { self?.openFile(file) { self?.preview(file) } }
        }
        pageView.pictures.didMissFiles = { [weak self] in self?.missedFiles += $0; self?.offerFolder() }
        pageView.noteTapped = { [weak self] in self?.showNote($0, at: $1) }
        pageView.willFind = { [weak self] in self?.closeFormatPanel(then: $0) }
        pageView.editLink = { [weak self] in self?.editLink() }
        formatBar.showFormats = { [weak self] in self?.showFormatPanel(from: $0) }
        NotificationCenter.default.addObserver(self, selector: #selector(willEnterForeground),
                                               name: UIApplication.willEnterForegroundNotification, object: nil)
        Task {
            await folderAccess.restore()
            if !folderAccess.isEmpty, shownDocument != nil { showPictures() }
        }
        navigationItem.leftItemsSupplementBackButton = true
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        updateBar(animated: false)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        if !isNarrow { closeFormatPanel(animated: false) }
    }

    @objc private func willEnterForeground() { (document as? MarkdownDocument)?.readOutsideChange() }

    override func navigationItemDidUpdate() {
        if isEditing, !isOpen { setEditing(false, animated: false) } else { updateBar(animated: false) }
        if isOpen, let shown = shownDocument, pageView.pictures.folder != shown.fileURL.deletingLastPathComponent() { showPictures() }
        guard !isOpen, let closed = shownDocument else { return }
        exporting?.cancel()
        closed.leavePage()
        shownDocument = nil
        missedFiles = []
        pageView.close()
    }

    override func documentDidOpen() {
        super.documentDidOpen()
        guard let document = document as? MarkdownDocument else { return }
        exporting?.cancel()
        shownDocument?.leavePage()
        shownDocument = document
        missedFiles = []
        document.show(in: pageView)
        setEditing(startsEditing, animated: true)
        startsEditing = false
        if let pendingFragment {
            view.layoutIfNeeded()
            pageView.scroll(toFragment: pendingFragment)
        }
        pendingFragment = nil
    }

    func open(_ url: URL, startsEditing: Bool = false, fragment: String? = nil) {
        setEditing(false, animated: false)
        let previous = opening
        opening = Task {
            await previous?.value
            if isOpen {
                guard await savesDocument() else { return }
                await document?.close()
            }
            self.startsEditing = startsEditing
            pendingFragment = fragment
            document = MarkdownDocument(fileURL: url)
        }
    }

    override func setEditing(_ editing: Bool, animated: Bool) {
        let wasEditing = isEditing
        super.setEditing(editing, animated: animated)
        updateBar(animated: animated)
        if wasEditing, !editing, isOpen { Task { if await savesDocument() { updateBar(animated: false) } } }
        if editing { pageView.beginEditing() } else { pageView.endEditing(); closeFormatPanel(animated: animated) { [weak self] in self?.offerFolder() } }
    }

    private var isOpen: Bool { document.map { !$0.documentState.contains(.closed) } ?? false }

    private var split: DocumentSplitViewController? { splitViewController as? DocumentSplitViewController }
    private var isNarrow: Bool { split?.isNarrow == true }
    private var hasBarAtSide: Bool {
        if #available(iOS 27.1, *) { traitCollection.verticalBarEdge != .unspecified } else { false }
    }
    private var showsSidebarOverPage = false

    private var wantsSidebar: Bool {
        get { isNarrow ? showsSidebarOverPage : UserDefaults.standard.bool(forKey: "showsOutline") }
        set { if isNarrow { showsSidebarOverPage = newValue } else { UserDefaults.standard.set(newValue, forKey: "showsOutline") } }
    }

    private var showsSidebar: Bool { isOpen && wantsSidebar }

    func widthDidChange() {
        showsSidebarOverPage = false
        closeFormatPanel()
        updateBar(animated: false)
    }

    private func placeSidebar() {
        guard let split else { return }
        split.presentsWithGesture = isNarrow && isOpen
        let mode: UISplitViewController.DisplayMode = !showsSidebar ? .secondaryOnly : isNarrow ? .oneOverSecondary : .oneBesideSecondary
        if split.preferredDisplayMode != mode { split.preferredDisplayMode = mode }
    }

    private func updateOutline() {
        guard showsSidebar else { return }
        switch pageView.headingInView {
        case .heading(let index): sidebar.show(pageView.headings, current: index)
        case .none: sidebar.show(pageView.headings, current: nil)
        case .busy:
            sidebar.show(pageView.headings, current: sidebar.current)
            updateOutlineSoon()
        }
    }

    private func updateOutlineSoon() {
        guard outlineUpdate == nil, showsSidebar else { return }
        outlineUpdate = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            self?.outlineUpdate = nil
            self?.updateOutline()
        }
    }

    private func updateBar(animated: Bool) {
        placeSidebar()
        updateOutline()
        navigationController?.setToolbarHidden(!isOpen || isEditing || !isNarrow, animated: animated)
        guard isOpen else { return }
        navigationItem.style = isNarrow ? .navigator : .editor
        toolbarItems = hasBarAtSide ? [editItem] : isNarrow ? [editItem, .flexibleSpace(), infoItem, shareItem, findItem] : []
        if #available(iOS 27.1, *) { moreItem.axisBehavior = isEditing ? .horizontalOnly : .automatic }
        if isEditing, hasBarAtSide {
            navigationItem.rightBarButtonItems = [doneItem, moreItem, .fixedSpace(0), undoItem]
        } else if isEditing {
            navigationItem.rightBarButtonItems = [doneItem, .fixedSpace(0), moreItem, editingShareItem, .fixedSpace(0), undoItem]
        } else if hasBarAtSide {
            navigationItem.rightBarButtonItems = [moreItem, findItem, shareItem, infoItem]
        } else if !isNarrow {
            navigationItem.rightBarButtonItems = [moreItem, findItem, .fixedSpace(0), editItem, shareItem, infoItem]
        } else {
            navigationItem.rightBarButtonItems = [moreItem]
        }
        updateFileHeader()
        navigationItem.title = document?.fileURL.lastPathComponent
        updateEditingItems()
        navigationItem.renameDelegate = isEditing ? nil : self
        navigationItem.titleView = isEditing ? UIView() : nil
        navigationItem.titleMenuProvider = isEditing ? nil : { UIMenu(children: $0) }
    }

    private func updateEditingItems() {
        guard isEditing else { return }
        let formatting = pageView.formatting
        formatBar.update(formatting)
        if formatPanel != nil, formatModel.state != formatting { formatModel.state = formatting }
        let isHidden = !pageView.coreUndoManager.canUndo
        if undoItem.isHidden != isHidden { undoItem.isHidden = isHidden }
    }

    private var moreActions: [UIMenuElement] {
        let history = pageView.coreUndoManager
        return [
            [editAction(isOn: isEditing), infoAction(), shareMenu(), findAction()],
            [undoAction(isEnabled: isEditing && history.canUndo),
             action(String(localized: "Redo"), "arrow.uturn.forward", isEnabled: isEditing && history.canRedo) { page, _ in page.pageView.redo() }],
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

    private func editAction(isOn: Bool = false) -> UIAction {
        action(String(localized: "Edit"), "highlighter", isOn: isOn) { page, _ in page.setEditing(!page.isEditing, animated: true) }
    }

    private func infoAction() -> UIAction { action(String(localized: "Document Info", defaultValue: "Info"), "info") { $0.showInfo(from: $1) } }

    private func shareMenu() -> UIMenu {
        UIMenu(title: String(localized: "Share"), image: UIImage(systemName: "square.and.arrow.up"), children: [
            action(String(localized: "Markdown Document"), "doc.text") { page, _ in page.shareMarkdown() },
            action(String(localized: "PDF Document"), "doc.richtext", isEnabled: exporting == nil) { page, _ in page.sharePDF() },
        ])
    }

    private func shareBarItem() -> UIBarButtonItem {
        UIBarButtonItem(title: String(localized: "Share"), image: UIImage(systemName: "square.and.arrow.up"),
                        menu: UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] in $0(self?.shareMenu().children ?? []) }]))
    }

    private func undoAction(isEnabled: Bool = true) -> UIAction {
        action(String(localized: "Undo"), "arrow.uturn.backward", isEnabled: isEnabled) { page, _ in page.pageView.undo() }
    }

    private func findAction() -> UIAction { action(String(localized: "Search"), "magnifyingglass") { page, _ in page.pageView.find(nil) } }

    private func withSavedFile(_ act: @escaping (URL) async -> Void) {
        guard let document else { return }
        Task {
            if await savesDocument() { await act(document.fileURL) }
        }
    }

    private func shareMarkdown() { withSavedFile { self.share($0) } }

    private func sharePDF() {
        makePDF { [weak self] copy, isDone in self?.share(copy, then: isDone) }
    }

    private func makePDF(then use: @escaping (_ copy: URL, _ isDone: @escaping () -> Void) -> Void) {
        guard exporting == nil, let document else { return }
        let source = document.fileURL, markdown = pageView.sourceData
        let name = source.deletingPathExtension().lastPathComponent
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let copy = folder.appending(path: name + ".pdf")
        exporting = Task {
            defer { exporting = nil }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try await DocumentPDF.write(markdown, name: name, folder: source.deletingLastPathComponent(), to: copy)
                try Task.checkCancellation()
                use(copy) { try? FileManager.default.removeItem(at: folder) }
            } catch {
                try? FileManager.default.removeItem(at: folder)
                if !Task.isCancelled { showError(error, in: self) }
            }
        }
    }

    private func savesDocument() async -> Bool {
        guard let document, await !document.autosave() else { return true }
        showError((document as? MarkdownDocument)?.lastError ?? CocoaError(.fileWriteUnknown), in: self)
        return false
    }

    private func share(_ url: URL, then didEnd: @escaping () -> Void = {}) {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.popoverPresentationController?.sourceItem = !isEditing ? shareItem : hasBarAtSide ? moreItem : editingShareItem
        controller.completionWithItemsHandler = { _, _, _, _ in didEnd() }
        top(of: self).present(controller, animated: true)
    }

    private func top(of controller: UIViewController) -> UIViewController {
        var top = controller
        while let next = top.presentedViewController, !next.isBeingDismissed, next !== formatPanel { top = next }
        return top
    }

    private func showError(_ error: Error, in controller: UIViewController) {
        showMessage(error.localizedDescription, in: controller)
    }

    private func showMessage(_ message: String, in controller: UIViewController) {
        let alert = UIAlertController(title: message, message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
        top(of: controller).present(alert, animated: true)
    }

    private func follow(_ link: String) {
        guard let folder = document?.fileURL.deletingLastPathComponent() else { return }
        switch MarkdownLinkTarget.resolve(href: link, assetBase: folder) {
        case .fragment(let fragment): pageView.scroll(toFragment: fragment)
        case .markdownFile(let file): openFile(file) { [weak self] in self?.open(URL(filePath: file.path), fragment: file.fragment?.removingPercentEncoding) }
        case .file(let file): openFile(file) { [weak self] in self?.preview(file) }
        case .external(let address):
            switch ExternalLinkPolicy.decision(for: address, defaults: .standard) {
            case .open: openOutside(address)
            case .confirm: confirm(address)
            case .blocked: break
            }
        case nil: break
        }
    }

    private func openOutside(_ address: URL) {
        UIApplication.shared.open(address) { [weak self] opened in
            guard let self, !opened else { return }
            showMessage(String(localized: "No application can open this link"), in: self)
        }
    }

    private func confirm(_ address: URL) {
        let scheme = (address.scheme ?? "").lowercased() + ":"
        let alert = UIAlertController(title: String(localized: "Allow this document to open “\(scheme)”?"),
                                      message: address.absoluteString, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: String(localized: "Allow"), style: .default) { [weak self] _ in self?.openOutside(address) })
        alert.addAction(UIAlertAction(title: String(localized: "Always Allow"), style: .default) { [weak self] _ in
            ExternalLinkPolicy.remember(address, defaults: .standard)
            self?.openOutside(address)
        })
        present(alert, animated: true)
    }

    private func openFile(_ file: URL, then open: @escaping () -> Void) {
        let opener = document
        Task {
            await folderAccess.restore()
            guard isOpen, document === opener else { return }
            guard folderAccess.isNeeded(for: file) else { return openReadable(file, then: open) }
            let folder = file.deletingLastPathComponent()
            folderAccess.ask(for: folder, in: self) { isRight in
                guard self.isOpen, self.document === opener else { return }
                self.folderWasChosen(isRight, for: folder)
                if isRight { self.openReadable(file, then: open) }
            }
        }
    }

    private func openReadable(_ file: URL, then open: () -> Void) {
        if FileManager.default.isReadableFile(atPath: file.path) {
            open()
        } else {
            let isThere = FileManager.default.fileExists(atPath: file.path)
            showError(CocoaError(isThere ? .fileReadNoPermission : .fileNoSuchFile, userInfo: [NSFilePathErrorKey: file.path]), in: self)
        }
    }

    private func offerFolder() {
        Task {
            await folderAccess.restore()
            guard !isEditing, presentedViewController == nil, let file = missedFiles.first(where: folderAccess.isNeeded) else { return }
            missedFiles = []
            let folder = file.deletingLastPathComponent()
            folderAccess.offer(folder, in: self) { self.folderWasChosen($0, for: folder) }
        }
    }

    private func folderWasChosen(_ isRight: Bool, for folder: URL) {
        if isRight {
            showPictures()
        } else {
            showMessage(String(localized: "The files are not in this folder. Choose the folder “\(folder.lastPathComponent)”."), in: self)
        }
    }

    private func showPictures() {
        guard let folder = document?.fileURL.deletingLastPathComponent() else { return }
        pageView.pictures.open(folder: folder)
        pageView.pageDidChange()
    }

    private func preview(_ file: URL, isCopy: Bool = false) {
        guard presentedViewController == nil else {
            if isCopy { try? FileManager.default.removeItem(at: file) }
            return
        }
        previewed = (file, isCopy)
        let preview = QLPreviewController()
        preview.dataSource = self
        preview.delegate = self
        present(preview, animated: true)
    }

    private func showNote(_ text: String, at rect: CGRect) {
        let controller = UIHostingController(rootView: NoteView(text: text))
        controller.sizingOptions = .preferredContentSize
        controller.modalPresentationStyle = .popover
        controller.popoverPresentationController?.sourceView = pageView
        controller.popoverPresentationController?.sourceRect = rect
        controller.popoverPresentationController?.delegate = self
        present(controller, animated: true)
    }

    private func showFormatPanel(from button: UIView) {
        guard presentedViewController == nil else { return }
        formatModel.state = pageView.formatting
        let panel = UIHostingController(rootView: FormatPanel(
            model: formatModel, page: pageView, close: { [weak self] in self?.closeFormatPanel() }))
        panel.modalPresentationStyle = .popover
        panel.safeAreaRegions = .container
        let width = isNarrow ? view.bounds.width : 400
        let height = panel.sizeThatFits(in: CGSize(width: width, height: 0)).height
        panel.preferredContentSize = CGSize(width: width, height: height)
        let popover = panel.popoverPresentationController
        popover?.sourceView = pageView
        popover?.sourceRect = pageView.convert(button.convert(button.bounds, to: nil), from: nil)
        popover?.passthroughViews = [split?.view ?? view, formatBar]
        popover?.delegate = self
        let sheet = popover?.adaptiveSheetPresentationController
        let detent = UISheetPresentationController.Detent.custom { _ in height }
        sheet?.detents = [detent]
        sheet?.largestUndimmedDetentIdentifier = detent.identifier
        sheet?.prefersEdgeAttachedInCompactHeight = true
        formatPanel = panel
        if isNarrow { pageView.panelHeight = height }
        super.present(panel, animated: true)
    }

    private func closeFormatPanel(animated: Bool = true, then didClose: (() -> Void)? = nil) {
        guard let panel = formatPanel else { didClose?(); return }
        pageView.panelHeight = 0
        if panel.isBeingDismissed, let transition = panel.transitionCoordinator {
            transition.animate(alongsideTransition: nil) { _ in didClose?() }
        } else {
            panel.dismiss(animated: animated) { [weak self] in
                self?.formatPanel = nil
                didClose?()
            }
        }
    }

    override func present(_ controller: UIViewController, animated: Bool, completion: (() -> Void)? = nil) {
        closeFormatPanel { super.present(controller, animated: animated, completion: completion) }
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

    private func showInfo(from item: UIBarButtonItem) {
        guard let fileURL = document?.fileURL else { return }
        let info = UIHostingController(rootView: DocumentInfoView(url: fileURL, markdown: pageView.source))
        info.modalPresentationStyle = .popover
        info.preferredContentSize = CGSize(width: 340, height: 520)
        info.popoverPresentationController?.sourceItem = item
        info.popoverPresentationController?.adaptiveSheetPresentationController.detents = [.medium(), .large()]
        present(info, animated: true)
    }
}

extension DocumentViewController: UISplitViewControllerDelegate {
    func splitViewController(_ split: UISplitViewController, willChangeTo mode: UISplitViewController.DisplayMode) {
        guard isOpen, self.split?.isResizing == false else { return }
        wantsSidebar = mode != .secondaryOnly
        if isNarrow, wantsSidebar { view.endEditing(true) }
        placeSidebar()
        updateOutline()
    }
}

extension DocumentViewController: UIDocumentBrowserViewControllerDelegate {
    private func makeDocument() {
        let file = FileActions.freeFile(String(localized: "Untitled"), type: "md", in: .documentsDirectory)
        do {
            try Data().write(to: file, options: .withoutOverwriting)
            open(file, startsEditing: true)
        } catch {
            showError(error, in: self)
        }
    }

    func documentBrowser(_ controller: UIDocumentBrowserViewController, didPickDocumentsAt urls: [URL]) {
        if let url = urls.first { open(url) }
    }

    func documentBrowser(_ controller: UIDocumentBrowserViewController,
                         didRequestDocumentCreationWithHandler handler: @escaping (URL?, UIDocumentBrowserViewController.ImportMode) -> Void) {
        let url = FileManager.default.temporaryDirectory.appending(path: String(localized: "Untitled") + ".md")
        do {
            try Data().write(to: url)
            handler(url, .move)
        } catch {
            handler(nil, .none)
        }
    }

    func documentBrowser(_ controller: UIDocumentBrowserViewController, didImportDocumentAt source: URL, toDestinationURL url: URL) {
        open(url, startsEditing: true)
    }

    func documentBrowser(_ controller: UIDocumentBrowserViewController, failedToImportDocumentAt url: URL, error: Error?) {
        if let error { showError(error, in: controller) }
    }
}

extension DocumentViewController: QLPreviewControllerDataSource, QLPreviewControllerDelegate {
    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { previewed!.file as NSURL }

    func previewControllerDidDismiss(_ controller: QLPreviewController) {
        guard let previewed, previewed.isCopy else { return }
        try? FileManager.default.removeItem(at: previewed.file)
    }
}

extension DocumentViewController: UIPopoverPresentationControllerDelegate {
    func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle {
        controller.presentedViewController === formatPanel && isNarrow ? .pageSheet : .none
    }

    func presentationControllerDidDismiss(_ controller: UIPresentationController) {
        guard controller.presentedViewController === formatPanel else { return }
        formatPanel = nil
        pageView.panelHeight = 0
    }
}

extension DocumentViewController: UINavigationItemRenameDelegate {
    private func updateFileHeader() {
        guard !isEditing, let document else {
            navigationItem.documentProperties = nil
            propertiesSource = nil
            return
        }
        let file = document.fileURL, date = document.fileModificationDate
        if let source = propertiesSource, source == (file, date) { return }
        propertiesSource = (file, date)
        let properties = UIDocumentProperties(url: file)
        properties.activityViewControllerProvider = { UIActivityViewController(activityItems: [file], applicationActivities: nil) }
        navigationItem.documentProperties = properties
    }

    private func follow(_ source: UIDocument?, to file: URL) {
        Task {
            for _ in 0..<10 where !isAt(file) { try? await Task.sleep(for: .milliseconds(50)) }
            if isAt(file) { updateBar(animated: false) } else { open(file, inPlaceOf: source) }
        }
    }

    private func open(_ file: URL, inPlaceOf source: UIDocument?) {
        if isOpen, source === document { open(file) }
    }

    private func isAt(_ file: URL) -> Bool { document?.fileURL.standardizedFileURL == file.standardizedFileURL }

    override func duplicate(_ sender: Any?) {
        let source = document
        withSavedFile { file in
            do {
                self.open(try await FileActions.duplicate(file), inPlaceOf: source)
            } catch let error as CocoaError where error.code == .fileWriteNoPermission {
                self.fileActions.pickPlace(for: file, isCopy: true, in: self) { self.open($0, inPlaceOf: source) }
            } catch {
                self.showError(error, in: self)
            }
        }
    }

    override func move(_ sender: Any?) {
        let source = document
        withSavedFile { self.fileActions.pickPlace(for: $0, isCopy: false, in: self) { self.follow(source, to: $0) } }
    }

    override func export(_ sender: Any?) {
        withSavedFile { self.fileActions.pickPlace(for: $0, isCopy: true, in: self) }
    }

    override func printContent(_ sender: Any?) {
        makePDF { [weak self] copy, isDone in
            guard let self else { return isDone() }
            let printer = UIPrintInteractionController.shared, info = UIPrintInfo.printInfo()
            info.jobName = copy.deletingPathExtension().lastPathComponent
            printer.printInfo = info
            printer.printingItem = copy
            let top = CGRect(x: view.bounds.midX, y: view.safeAreaInsets.top, width: 1, height: 1)
            let isShown = printer.present(from: top, in: view, animated: true) { _, _, _ in isDone() }
            if !isShown { isDone() }
        }
    }

    func navigationItem(_: UINavigationItem, willBeginRenamingWith title: String,
                        selectedRange: Range<String.Index>) -> (String, Range<String.Index>) {
        let name = document?.fileURL.deletingPathExtension().lastPathComponent ?? title
        return (name, name.startIndex..<name.endIndex)
    }

    func navigationItem(_: UINavigationItem, shouldEndRenamingWith title: String) -> Bool { !title.isEmpty }

    func navigationItem(_: UINavigationItem, didEndRenamingWith title: String) {
        updateBar(animated: false)
        let source = document
        withSavedFile { file in
            let ending = "." + file.pathExtension, old = file.deletingPathExtension().lastPathComponent
            guard title != old else { return }
            let name = title.hasSuffix(ending) ? String(title.dropLast(ending.count)) : title
            guard !name.isEmpty, name != old else { return }
            do {
                self.follow(source, to: try await self.launchOptions.browserViewController.renameDocument(at: file, proposedName: name))
            } catch {
                self.showError(error, in: self)
            }
        }
    }
}
