import MDCore
import UIKit

final class FormatBar: UIView {
    private weak var page: PageView?
    private let glass = UIVisualEffectView(effect: FormatBar.glassEffect)
    private let scroll = UIScrollView()
    private let row = UIStackView()
    private var marks: [(button: UIButton, isOn: (mdcore_formatting) -> Bool)] = []

    private var indents: [UIButton] = []

    var editLink: (() -> Void)?

    private static let height: CGFloat = 48
    private static let margin: CGFloat = 8
    private static let spacing: CGFloat = 70
    private static let minimumSpacing: CGFloat = 56
    private static let leadingTrim: CGFloat = 5

    private static var glassEffect: UIGlassEffect {
        let effect = UIGlassEffect(style: .regular)
        effect.isInteractive = true
        return effect
    }

    init(page: PageView) {
        self.page = page
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: Self.height + Self.margin))
        autoresizingMask = .flexibleWidth
        glass.cornerConfiguration = .capsule()
        glass.clipsToBounds = true
        scroll.showsHorizontalScrollIndicator = false
        addSubview(glass)
        addInteraction(UILargeContentViewerInteraction())
        glass.contentView.addSubview(scroll)
        row.distribution = .fillEqually
        scroll.addSubview(row)
        addButtons()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var laidOutWidth: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        let room = bounds.inset(by: safeAreaInsets).width - 2 * Self.margin
        let count = CGFloat(row.arrangedSubviews.count)
        let fitting = room / count
        let content = count * (fitting < Self.minimumSpacing ? Self.spacing : min(fitting, Self.spacing))
        let width = min(content, room)
        let isMirrored = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let scrolled = isMirrored ? row.frame.width - laidOutWidth - scroll.contentOffset.x : scroll.contentOffset.x
        glass.frame = CGRect(x: (bounds.width - width) / 2, y: 0, width: width, height: Self.height)
        scroll.frame = glass.bounds
        row.frame = CGRect(x: 0, y: 0, width: content, height: Self.height)
        scroll.contentSize = row.frame.size
        let trim = content > room ? Self.leadingTrim : 0
        scroll.contentInset = UIEdgeInsets(top: 0, left: isMirrored ? 0 : -trim, bottom: 0, right: isMirrored ? -trim : 0)
        guard width != laidOutWidth else { return }
        let start = laidOutWidth > 0 ? max(min(scrolled, content - width), trim) : trim
        laidOutWidth = width
        scroll.contentOffset.x = isMirrored ? content - start - width : start
    }

    func update() {
        guard let state = page?.formatting else { return }
        for mark in marks { mark.button.isSelected = mark.isOn(state) }
        let canIndent = state.list != Int32(MDCORE_LIST_NONE.rawValue) || state.block == Int32(MDCORE_BLOCK_FENCED.rawValue)
            || state.block == Int32(MDCORE_BLOCK_PLAIN.rawValue)
        for button in indents { button.isEnabled = canIndent }
    }

    private func addButtons() {
        let styles = button(String(localized: "Text Style"), "textformat.alt")
        styles.showsMenuAsPrimaryAction = true
        styles.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] in $0(self?.styleActions ?? []) }])

        addList(String(localized: "Checklist"), "checklist", MDCORE_LIST_TASK)
        add(String(localized: "Table"), "tablecells") { $0.insertTable() }
        add(String(localized: "Link"), "link", isOn: { $0.link }) { [weak self] _ in self?.editLink?() }

        addStyle(String(localized: "Bold"), "bold", MDCORE_FORMAT_BOLD)
        addStyle(String(localized: "Italic"), "italic", MDCORE_FORMAT_ITALIC)
        addStyle(String(localized: "Strikethrough"), "strikethrough", MDCORE_FORMAT_STRIKE)
        addStyle(String(localized: "Code"), "chevron.left.forwardslash.chevron.right", MDCORE_FORMAT_CODE)

        addList(String(localized: "Bulleted List"), "list.bullet", MDCORE_LIST_BULLET)
        addList(String(localized: "Numbered List"), "list.number", MDCORE_LIST_ORDERED)
        indents = [add(String(localized: "Decrease Indent"), "decrease.indent") { $0.format { mdcore_indent($0, true) } },
                   add(String(localized: "Increase Indent"), "increase.indent") { $0.format { mdcore_indent($0, false) } }]
    }

    private func addStyle(_ title: String, _ symbol: String, _ format: mdcore_format) {
        add(title, symbol, isOn: { $0.formats & 1 << format.rawValue != 0 }) {
            $0.format { mdcore_format_toggle($0, Int32(format.rawValue)) }
        }
    }

    private func addList(_ title: String, _ symbol: String, _ list: mdcore_list) {
        let list = Int32(list.rawValue)
        add(title, symbol, isOn: { $0.list == list }) { $0.format { mdcore_format_list($0, list, true) } }
    }

    @discardableResult
    private func add(_ title: String, _ symbol: String, isOn: ((mdcore_formatting) -> Bool)? = nil,
                     run: @escaping (PageView) -> Void) -> UIButton {
        let button = button(title, symbol)
        button.addAction(UIAction { [weak self] _ in
            if let page = self?.page { run(page) }
        }, for: .primaryActionTriggered)
        if let isOn { marks.append((button, isOn)) }
        return button
    }

    @discardableResult
    private func button(_ title: String, _ symbol: String) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: symbol)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
        configuration.background.backgroundColor = .clear
        let button = UIButton(configuration: configuration)
        button.configurationUpdateHandler = { button in
            button.configuration?.baseForegroundColor = !button.isEnabled ? .tertiaryLabel : button.isSelected ? .tintColor : .label
        }
        button.accessibilityLabel = title
        button.showsLargeContentViewer = true
        button.largeContentTitle = title
        row.addArrangedSubview(button)
        return button
    }

    private var styleActions: [UIMenuElement] {
        guard let state = page?.formatting else { return [] }
        let headings = [String(localized: "Body"), String(localized: "Title"), String(localized: "Heading"), String(localized: "Subheading")]
        let isTask = state.list == Int32(MDCORE_LIST_TASK.rawValue)
        let isCode = state.block == Int32(MDCORE_BLOCK_PLAIN.rawValue) || state.block == Int32(MDCORE_BLOCK_FENCED.rawValue)
        let isText = !isCode && state.block != Int32(MDCORE_BLOCK_TABLE.rawValue)
        let levels = headings.enumerated().map { level, title in
            UIAction(title: title, attributes: isTask && level > 0 ? .disabled : [],
                     state: isText && state.heading == Int32(level) ? .on : .off) { [weak self] _ in
                self?.page?.format { mdcore_format_heading($0, Int32(level)) }
            }
        }
        let quote = UIAction(title: String(localized: "Quote"), image: UIImage(systemName: "text.quote"), state: state.quote ? .on : .off) { [weak self] _ in
            self?.page?.format { mdcore_format_quote($0) }
        }
        let code = UIAction(title: String(localized: "Code Block"), image: UIImage(systemName: "curlybraces"), state: isCode ? .on : .off) { [weak self] _ in
            self?.page?.format { mdcore_format_block($0, Int32((isCode ? MDCORE_BLOCK_NONE : MDCORE_BLOCK_PLAIN).rawValue), nil, 0) }
        }
        return [UIMenu(options: .displayInline, children: levels), UIMenu(options: .displayInline, children: [quote, code])]
    }
}
