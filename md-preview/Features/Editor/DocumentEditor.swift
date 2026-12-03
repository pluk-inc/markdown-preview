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
    /// Puts a change that a control of the editor still holds (the field
    /// of the label of a code card) in the text, before a save or the
    /// end of Edit mode takes the text.
    func commitPendingEdits()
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
    func commitPendingEdits() {}
}

extension EditorViewController: DocumentEditor {}
