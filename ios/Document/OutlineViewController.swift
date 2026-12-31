import UIKit

final class OutlineViewController: UITableViewController {
    private let headings: [PageHeading]
    private let current: Int?
    private let select: (Int) -> Void
    private let topLevel: Int

    init(headings: [PageHeading], current: Int?, select: @escaping (Int) -> Void) {
        self.headings = headings
        self.current = current
        self.select = select
        topLevel = headings.map(\.level).min() ?? 1
        super.init(style: .plain)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Table of Contents")
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        tableView.backgroundColor = .clear
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "heading")
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        if let current { tableView.scrollToRow(at: IndexPath(row: current, section: 0), at: .middle, animated: false) }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { headings.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "heading", for: indexPath)
        let heading = headings[indexPath.row]
        var content = cell.defaultContentConfiguration()
        content.text = heading.title
        content.textProperties.font = .preferredFont(forTextStyle: heading.level == topLevel ? .headline : .body)
        content.textProperties.color = indexPath.row == current ? .tintColor : .label
        content.directionalLayoutMargins.leading += CGFloat(heading.level - topLevel) * 16
        cell.contentConfiguration = content
        cell.backgroundColor = .clear
        cell.accessibilityTraits = indexPath.row == current ? [.button, .selected] : .button
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        dismiss(animated: true)
        select(indexPath.row)
    }
}
