//
//  DocumentEditor.swift
//  md-preview
//

import Foundation

/// What an edit session needs of the view that the reader types in. Two
/// views are one: the web editor, and the native renderer's view when the
/// native renderer is on.
@MainActor
protocol DocumentEditor: AnyObject {
    /// The reader changed the text.
    var contentDidChange: (() -> Void)? { get set }
    /// The reader asked to leave Edit mode (Escape).
    var cancelRequested: (() -> Void)? { get set }
    /// The Markdown text as it is now.
    func fetchMarkdown(_ completion: @escaping (String?) -> Void)
    /// Takes another text: the file changed on disk and the reader chose it.
    func load(markdown: String, assetBaseURL: URL?)
    /// The outline of the text as it is now, when the view has it with no
    /// parse of the text. nil: the session gets the text and parses it.
    func currentOutline() -> [TOCItem]?
}

extension DocumentEditor {
    func currentOutline() -> [TOCItem]? { nil }
}

extension EditorViewController: DocumentEditor {}

/// The groups of controls of the formatting bar. An editor names the
/// ones that it has commands for; the bar shows only those.
struct FormattingControls: OptionSet {
    let rawValue: Int
    /// The text style of the block: body text or a heading.
    static let heading = FormattingControls(rawValue: 1 << 0)
    /// Bold, italic, and struck text.
    static let emphasis = FormattingControls(rawValue: 1 << 1)
    static let link = FormattingControls(rawValue: 1 << 2)
    static let lists = FormattingControls(rawValue: 1 << 3)
    /// Quote, code, and table.
    static let styling = FormattingControls(rawValue: 1 << 4)
    /// The switch between the formatted text and the Markdown source.
    static let sourceMode = FormattingControls(rawValue: 1 << 5)
    static let all: FormattingControls = [.heading, .emphasis, .link, .lists, .styling, .sourceMode]
}

/// What the formatting bar and the Format menu need of the view that the
/// reader types in.
@MainActor
protocol FormattingEditor: AnyObject {
    /// The controls that the editor has commands for.
    var formattingControls: FormattingControls { get }
    /// The style of the text at the caret changed: the level of its
    /// heading (0 for none), the commands that are on there, and the text
    /// that is selected.
    var formattingDidChange: ((Int, Set<String>, String?) -> Void)? { get set }
    /// True for a command of the Format menu that `exec` has.
    func canExec(_ command: String) -> Bool
    /// Runs a command of the bar or of the Format menu ("bold", "h1").
    func exec(_ command: String)
    /// The level of the heading at the caret, 0 for body text: for the
    /// popover of the text style.
    func fetchHeadingLevel(_ completion: @escaping (Int) -> Void)
    /// The list of the item at the caret ("none", "bullet", "ordered",
    /// "task"): for the popover of the lists.
    func fetchListStyle(_ completion: @escaping (String) -> Void)
    /// Makes list items of a style of the blocks of the selection, or
    /// body text of them with "none".
    func setListStyle(_ style: String)
    /// The style of the block at the caret ("none", "quote", "code",
    /// "plain", "fenced", "table"): for the popover of the block styles.
    func fetchBlockStyle(_ completion: @escaping (String) -> Void)
    /// Gives the blocks of the selection a style of that popover;
    /// "fenced" with the language of the code, "none" takes the style
    /// of the block away, and "table" puts a new table in.
    func setBlockStyle(_ style: String, language: String)
    /// The range of the source that a link is for, and its text: the
    /// selection, or with `expandingLink` all of the link that it is in.
    /// Nil where the editor makes no link.
    func fetchLinkSelection(expandingLink: Bool, _ completion: @escaping (EditorViewController.LinkSelection?) -> Void)
    /// Puts a link in the place of a range that `fetchLinkSelection` gave.
    func insertLink(text: String, url: String, from: Int, to: Int)
    /// True when the Link command opens the popover of the bar and the
    /// editor has no command of its own that makes a link.
    var linkUsesPopover: Bool { get }
    /// A control of the bar closed with no command: the editor tells
    /// the bar the styles at the caret again.
    func formattingControlClosed()
}

extension EditorViewController: FormattingEditor {
    var formattingControls: FormattingControls { .all }
    func canExec(_ command: String) -> Bool { true }
    var linkUsesPopover: Bool { false }
    func formattingControlClosed() {}
}
