//
//  EditorBlockStyleItem.swift
//  md-preview
//
//  The block styles of an editor's context menu: Plain Text Block, Code
//  Block with its languages, and Insert Table. The web editor and the
//  native view have the same items; each gives the function that sets a
//  style (`FormattingEditor.setBlockStyle`).
//

import AppKit

@MainActor
final class EditorBlockStyleItem: NSObject {
    private let style: String
    private let language: String
    private let apply: (String, String) -> Void

    private init(style: String, language: String, apply: @escaping (String, String) -> Void) {
        self.style = style
        self.language = language
        self.apply = apply
    }

    /// Plain Text Block, and Code Block with its languages.
    static func codeItems(_ apply: @escaping (_ style: String, _ language: String) -> Void) -> [NSMenuItem] {
        let codeBlock = NSMenuItem(title: NSLocalizedString("Code Block", comment: "Editor context menu: submenu with the languages for a fenced code block"),
                                   action: nil,
                                   keyEquivalent: "")
        let languages = NSMenu()
        for language in CodeLanguageCatalog.all {
            languages.addItem(item(language.displayName, style: "fenced", language: language.id, apply))
        }
        codeBlock.submenu = languages
        return [
            item(NSLocalizedString("Plain Text Block", comment: "Editor context menu: make the paragraph a code block without a language"),
                 style: "plain", apply),
            codeBlock,
        ]
    }

    /// Insert Table.
    static func tableItem(_ apply: @escaping (_ style: String, _ language: String) -> Void) -> NSMenuItem {
        item(NSLocalizedString("Insert Table", comment: "Editor context menu: insert a Markdown table"), style: "table", apply)
    }

    /// The item keeps its choice: the menu holds it as the represented
    /// object, as a target is not kept.
    private static func item(_ title: String, style: String, language: String = "",
                             _ apply: @escaping (String, String) -> Void) -> NSMenuItem {
        let choice = EditorBlockStyleItem(style: style, language: language, apply: apply)
        let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
        item.target = choice
        item.representedObject = choice
        return item
    }

    @objc private func choose(_ sender: Any?) {
        if !language.isEmpty { CodeLanguageCatalog.remember(language) }
        apply(style, language)
    }
}
