//
//  CodeLanguageList.swift
//  md-preview
//
//  The list of the languages of a code block, in a popover on the pill of
//  the language (Edit mode of the native page): a search field and the
//  names below it. The reader takes a name, or types one that the list
//  does not have.
//

import AppKit
import MDCore

/// How the name of a language reads: the first word of the line of a
/// fence ("cpp") as the name that people know ("C++").
enum CodeLanguageNames {
    /// The name that the pill and the list show for the word of a fence.
    /// A word with no known name shows as it is written; a fence with no
    /// word is "Code".
    static func shown(_ fenceWord: String) -> String {
        if fenceWord.isEmpty { return NSLocalizedString("Code", comment: "Name shown for a code block with no language") }
        return known[fenceWord.lowercased()] ?? fenceWord
    }

    /// The names that the list offers: those of the languages whose code
    /// has colors, as the core gives them, in the order of the names
    /// that show.
    static let offered: [(word: String, shown: String)] = {
        var words: [String] = []
        var length = 0
        while let bytes = mdcore_code_language_name(words.count, &length) {
            words.append(String(decoding: UnsafeRawBufferPointer(start: bytes, count: length), as: UTF8.self))
        }
        return words.map { (word: $0, shown: shown($0)) }
            .sorted { $0.shown.localizedCaseInsensitiveCompare($1.shown) == .orderedAscending }
    }()

    /// The names of the languages, and of the other words that a fence
    /// often has for them. They are names, the same in each language of
    /// the app.
    private static let known: [String: String] = [
        "bash": "Bash", "sh": "Shell", "zsh": "Zsh", "shell": "Shell", "console": "Console",
        "c": "C", "h": "C",
        "cpp": "C++", "c++": "C++", "cc": "C++", "cxx": "C++", "hpp": "C++",
        "csharp": "C#", "cs": "C#", "c#": "C#",
        "css": "CSS", "diff": "Diff", "patch": "Diff",
        "go": "Go", "golang": "Go",
        "graphql": "GraphQL", "gql": "GraphQL",
        "ini": "INI", "toml": "TOML",
        "java": "Java",
        "javascript": "JavaScript", "js": "JavaScript", "mjs": "JavaScript", "cjs": "JavaScript", "jsx": "JSX",
        "json": "JSON", "jsonc": "JSON", "json5": "JSON5",
        "kotlin": "Kotlin", "kt": "Kotlin",
        "less": "Less", "lua": "Lua",
        "makefile": "Makefile", "make": "Makefile", "mk": "Makefile",
        "markdown": "Markdown", "md": "Markdown",
        "objectivec": "Objective-C", "objc": "Objective-C", "obj-c": "Objective-C", "mm": "Objective-C++",
        "perl": "Perl", "pl": "Perl",
        "php": "PHP", "php-template": "PHP Template",
        "plaintext": "Plain Text", "text": "Plain Text", "txt": "Plain Text",
        "python": "Python", "py": "Python", "python-repl": "Python REPL", "pycon": "Python REPL",
        "r": "R",
        "ruby": "Ruby", "rb": "Ruby",
        "rust": "Rust", "rs": "Rust",
        "scss": "SCSS",
        "shellsession": "Shell Session",
        "sql": "SQL", "swift": "Swift",
        "terraform": "Terraform", "tf": "Terraform", "hcl": "HCL",
        "typescript": "TypeScript", "ts": "TypeScript", "mts": "TypeScript", "cts": "TypeScript", "tsx": "TSX",
        "vbnet": "Visual Basic", "vb": "Visual Basic",
        "wasm": "WebAssembly",
        "xml": "XML", "html": "HTML", "xhtml": "XHTML", "svg": "SVG", "plist": "Property List",
        "yaml": "YAML", "yml": "YAML",
        "mermaid": "Mermaid", "math": "Math", "latex": "LaTeX", "tex": "TeX",
    ]
}

/// The contents of the popover: the search field with the keys, and the
/// rows of the names that fit its text.
final class CodeLanguageList: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    /// The reader took a name: the word for the line of the fence ("" for
    /// no language).
    var onChoose: ((String) -> Void)?

    /// One row: the name that shows, and the word that the fence gets.
    private struct Row {
        var title: String
        var word: String
    }

    /// The word of the fence now, in small letters. Its row has the check
    /// mark: the row of that word, or of its name ("js" is the row of
    /// "JavaScript").
    private let current: String
    private var rows: [Row] = []
    private let search = NSSearchField()
    private let table = NSTableView()
    private let scroll = NSScrollView()

    private static let rowHeight: CGFloat = 24
    private static let width: CGFloat = 220
    private static let mostRows = 10

    /// `current`: the word of the fence now, which has the check mark.
    init(current: String) {
        self.current = current.lowercased()
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        search.placeholderString = NSLocalizedString("Search", comment: "Search field")
        search.delegate = self
        search.focusRingType = .none
        search.controlSize = .regular
        search.translatesAutoresizingMaskIntoConstraints = false
        search.setAccessibilityLabel(NSLocalizedString("Code block language",
                                                       comment: "Accessibility label of the control that shows and changes the language of a code block"))

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .inset
        table.rowHeight = Self.rowHeight
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.backgroundColor = .clear
        table.allowsEmptySelection = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)
        // The search field keeps the keys: the arrows move the selection
        // from there.
        table.refusesFirstResponder = true

        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let root = NSView()
        root.addSubview(search)
        root.addSubview(scroll)
        let height = scroll.heightAnchor.constraint(equalToConstant: Self.rowHeight * CGFloat(Self.mostRows))
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: Self.width),
            search.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
            search.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 10),
            search.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -10),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -6),
            height,
        ])
        view = root
        filter()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        view.window?.makeFirstResponder(search)
    }

    // MARK: - The rows

    /// The rows for the text of the search field. With no text: "No
    /// Language" and each name, with the row of the language of the block
    /// selected. With text: the names that start with it, then those that
    /// have it, and a row that takes the text itself as the name when no
    /// row is that name.
    private func filter() {
        let query = search.stringValue.trimmingCharacters(in: .whitespaces)
        let offered = CodeLanguageNames.offered.map { Row(title: $0.shown, word: $0.word) }
        if query.isEmpty {
            rows = [Row(title: NSLocalizedString("No Language", comment: "The choice of no language for a code block"), word: "")] + offered
        } else {
            let fits: (Row, (String) -> Bool) -> Bool = { row, test in test(row.title.lowercased()) || test(row.word) }
            let lower = query.lowercased()
            let starts = offered.filter { fits($0) { $0.hasPrefix(lower) } }
            let has = offered.filter { row in fits(row) { $0.contains(lower) } && !fits(row) { $0.hasPrefix(lower) } }
            rows = starts + has
            let isRow = rows.contains { $0.word == lower || $0.title.lowercased() == lower }
            // The line of a fence has its language as one word.
            if !isRow, !query.contains(where: \.isWhitespace) {
                rows.append(Row(title: String(format: NSLocalizedString("Use “%@”", comment: "The choice of a typed name as the language of a code block"), query),
                                word: query))
            }
        }
        table.reloadData()
        let selected = query.isEmpty ? rows.firstIndex(where: isCurrent) : (rows.isEmpty ? nil : 0)
        if let selected {
            table.selectRowIndexes([selected], byExtendingSelection: false)
            table.scrollRowToVisible(selected)
        } else {
            table.deselectAll(nil)
        }
    }

    private func isCurrent(_ row: Row) -> Bool {
        row.word == current || (!current.isEmpty && !row.word.isEmpty && row.title == CodeLanguageNames.shown(current))
    }

    private func choose(_ row: Int) {
        guard rows.indices.contains(row) else { return }
        onChoose?(rows[row].word)
    }

    @objc private func rowClicked() {
        choose(table.clickedRow)
    }

    // MARK: - The search field

    func controlTextDidChange(_ notification: Notification) {
        filter()
    }

    /// The arrows move the selection of the list, and Return takes its
    /// row, while the search field has the keys.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)):
            guard !rows.isEmpty else { return true }
            let step = commandSelector == #selector(NSResponder.moveDown(_:)) ? 1 : -1
            let from = table.selectedRow < 0 ? (step > 0 ? -1 : rows.count) : table.selectedRow
            let to = min(max(from + step, 0), rows.count - 1)
            table.selectRowIndexes([to], byExtendingSelection: false)
            table.scrollRowToVisible(to)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            choose(table.selectedRow)
            return true
        default:
            return false
        }
    }

    // MARK: - The table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("language")
        let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? NSTableCellView ?? {
            let cell = NSTableCellView()
            cell.identifier = identifier
            let check = NSImageView()
            check.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
            check.translatesAutoresizingMaskIntoConstraints = false
            let text = NSTextField(labelWithString: "")
            text.lineBreakMode = .byTruncatingTail
            text.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(check)
            cell.addSubview(text)
            cell.imageView = check
            cell.textField = text
            NSLayoutConstraint.activate([
                check.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                check.widthAnchor.constraint(equalToConstant: 14),
                check.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                text.leadingAnchor.constraint(equalTo: check.trailingAnchor, constant: 4),
                text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            return cell
        }()
        cell.textField?.stringValue = rows[row].title
        cell.imageView?.isHidden = !isCurrent(rows[row])
        return cell
    }
}
