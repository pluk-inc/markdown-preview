import MDCore

struct FormatCommand {
    let title: String
    let symbol: String
    var isOn: (mdcore_formatting) -> Bool = { _ in false }
    var isEnabled: (mdcore_formatting) -> Bool = { _ in true }
    let run: (PageView) -> Void

    static let bold = style(String(localized: "Bold"), "bold", MDCORE_FORMAT_BOLD)
    static let italic = style(String(localized: "Italic"), "italic", MDCORE_FORMAT_ITALIC)
    static let strikethrough = style(String(localized: "Strikethrough"), "strikethrough", MDCORE_FORMAT_STRIKE)
    static let code = style(String(localized: "Code"), "chevron.left.forwardslash.chevron.right", MDCORE_FORMAT_CODE)
    static let checklist = list(String(localized: "Checklist"), "checklist", MDCORE_LIST_TASK)
    static let bullets = list(String(localized: "Bulleted List"), "list.bullet", MDCORE_LIST_BULLET)
    static let numbers = list(String(localized: "Numbered List"), "list.number", MDCORE_LIST_ORDERED)
    static let table = FormatCommand(title: String(localized: "Table"), symbol: "tablecells") { $0.insertTable() }
    static let outdent = FormatCommand(title: String(localized: "Decrease Indent"), symbol: "decrease.indent", isEnabled: \.canIndent) {
        $0.format { mdcore_indent($0, true) }
    }
    static let indent = FormatCommand(title: String(localized: "Increase Indent"), symbol: "increase.indent", isEnabled: \.canIndent) {
        $0.format { mdcore_indent($0, false) }
    }
    static let quote = FormatCommand(title: String(localized: "Quote"), symbol: "text.quote", isOn: \.quote) {
        $0.format { mdcore_format_quote($0) }
    }

    static let link = FormatCommand(title: String(localized: "Link"), symbol: "link", isOn: \.link) { $0.editLink?() }

    private static func style(_ title: String, _ symbol: String, _ format: mdcore_format) -> FormatCommand {
        FormatCommand(title: title, symbol: symbol, isOn: { $0.formats & 1 << format.rawValue != 0 }) {
            $0.format { mdcore_format_toggle($0, Int32(format.rawValue)) }
        }
    }

    private static func list(_ title: String, _ symbol: String, _ list: mdcore_list) -> FormatCommand {
        let list = Int32(list.rawValue)
        return FormatCommand(title: title, symbol: symbol, isOn: { $0.list == list }) { $0.format { mdcore_format_list($0, list, true) } }
    }
}

extension mdcore_formatting: @retroactive Equatable {
    public static func == (a: Self, b: Self) -> Bool {
        (a.formats, a.heading, a.list, a.quote, a.link, a.block) == (b.formats, b.heading, b.list, b.quote, b.link, b.block)
    }

    var isCode: Bool { block == Int32(MDCORE_BLOCK_PLAIN.rawValue) || block == Int32(MDCORE_BLOCK_FENCED.rawValue) }
    var isText: Bool { !isCode && block != Int32(MDCORE_BLOCK_TABLE.rawValue) }
    var isTask: Bool { list == Int32(MDCORE_LIST_TASK.rawValue) }
    var canIndent: Bool { isCode || list != Int32(MDCORE_LIST_NONE.rawValue) }
}
