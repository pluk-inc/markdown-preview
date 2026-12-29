//
//  FindSheet.swift
//  md-preview
//

import AppKit

@MainActor
final class FindSheet: NSObject {

    private let sheet = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
    private let queryField = NSTextField()

    static func present(on window: NSWindow, query: String, onFind: @escaping (String) -> Void) {
        guard window.attachedSheet == nil else { return }
        let findSheet = FindSheet(query: query)
        window.beginSheet(findSheet.sheet) { response in
            guard response == .OK else { return }
            onFind(findSheet.queryField.stringValue)
        }
    }

    private init(query: String) {
        super.init()
        let searchInDocument = NSLocalizedString(
            "Search in Document",
            comment: "Toolbar search field tooltip and placeholder"
        )
        queryField.stringValue = query
        queryField.placeholderString = searchInDocument
        queryField.setAccessibilityLabel(searchInDocument)
        queryField.usesSingleLineMode = true
        queryField.cell?.isScrollable = true

        let cancelButton = NSButton(
            title: NSLocalizedString("Cancel", comment: "Alert button"),
            target: self,
            action: #selector(cancel(_:))
        )
        cancelButton.keyEquivalent = "\u{1b}"
        let okButton = NSButton(
            title: NSLocalizedString("OK", comment: "Alert button"),
            target: self,
            action: #selector(confirm(_:))
        )
        okButton.keyEquivalent = "\r"

        let buttons = NSStackView(views: [cancelButton, okButton])
        buttons.distribution = .fillEqually
        let content = NSView()
        for view in [queryField, buttons] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            queryField.widthAnchor.constraint(equalToConstant: 260),
            queryField.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            queryField.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            queryField.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            buttons.topAnchor.constraint(equalTo: queryField.bottomAnchor, constant: 12),
            buttons.trailingAnchor.constraint(equalTo: queryField.trailingAnchor),
            buttons.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
        ])

        sheet.contentView = content
        sheet.setContentSize(content.fittingSize)
        sheet.initialFirstResponder = queryField
    }

    @objc private func confirm(_ sender: Any?) {
        sheet.sheetParent?.endSheet(sheet, returnCode: .OK)
    }

    @objc private func cancel(_ sender: Any?) {
        sheet.sheetParent?.endSheet(sheet, returnCode: .cancel)
    }
}
