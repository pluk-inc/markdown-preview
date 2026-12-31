import UIKit

final class OutlineViewController: UITableViewController {
    private var headings: [PageHeading] = []
    private(set) var current: Int?
    private var topLevel = 1
    private let isSidebar: Bool
    private let select: (Int) -> Void

    init(isSidebar: Bool = false, select: @escaping (Int) -> Void) {
        self.isSidebar = isSidebar
        self.select = select
        super.init(style: .plain)
        if !isSidebar { title = String(localized: "Table of Contents") }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.backgroundColor = .clear
        if isSidebar {
            tableView.separatorStyle = .none
            tableView.traitOverrides.listEnvironment = .sidebar
        }
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "heading")
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        if let current { tableView.scrollToRow(at: IndexPath(row: current, section: 0), at: .middle, animated: false) }
    }

    func show(_ headings: [PageHeading], current: Int?) {
        let current = current.flatMap { headings.indices.contains($0) ? $0 : nil }
        guard headings != self.headings || current != self.current else { return }
        let before = (headings: self.headings, current: self.current, topLevel: topLevel)
        self.headings = headings
        self.current = current
        topLevel = headings.map(\.level).min() ?? 1
        guard isViewLoaded else { return }
        let hasSameRows = headings.count == before.headings.count && topLevel == before.topLevel
        if hasSameRows {
            let changed = headings.indices.filter {
                headings[$0] != before.headings[$0] || ($0 == current) != ($0 == before.current)
            }
            tableView.reconfigureRows(at: changed.map { IndexPath(row: $0, section: 0) })
        } else {
            tableView.reloadData()
        }
        guard view.window != nil, let current, current != before.current,
              !tableView.isTracking, !tableView.isDecelerating else { return }
        tableView.scrollToRow(at: IndexPath(row: current, section: 0), at: .none, animated: hasSameRows)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { headings.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "heading", for: indexPath)
        let heading = headings[indexPath.row]
        let isCurrent = indexPath.row == current
        var content = cell.defaultContentConfiguration()
        content.text = heading.title
        content.textProperties.font = .preferredFont(forTextStyle: heading.level == topLevel ? .headline : .body)
        content.textProperties.numberOfLines = 0
        content.textProperties.color = isCurrent && !isSidebar ? .tintColor : .label
        content.directionalLayoutMargins.leading += CGFloat(heading.level - topLevel) * 16
        if isSidebar { content.directionalLayoutMargins.leading += 10 }
        cell.contentConfiguration = content
        if isSidebar {
            cell.automaticallyUpdatesBackgroundConfiguration = false
            cell.configurationUpdateHandler = { cell, state in
                var state = state
                state.isSelected = isCurrent
                var background = UIBackgroundConfiguration.listCell().updated(for: state)
                background.backgroundInsets.leading = 10
                background.backgroundInsets.trailing = 10
                cell.backgroundConfiguration = background
            }
        } else {
            cell.backgroundColor = .clear
        }
        cell.accessibilityTraits = isCurrent ? [.button, .selected] : .button
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        select(indexPath.row)
    }
}
