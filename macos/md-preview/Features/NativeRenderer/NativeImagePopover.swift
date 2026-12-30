//
//  NativeImagePopover.swift
//  md-preview
//
//  What a reader changes of an image in Edit mode of the native page: its
//  description, its file, or the image itself.
//

import AppKit

/// The content of the popover that a click on a picture opens in Edit mode.
/// The picture stays a picture: its Markdown never shows. The view only
/// asks; the owner (`NativeRendererView`) changes the document.
@MainActor
final class NativeImagePopoverController: NSViewController, NSTextFieldDelegate {
    /// The reader gave the image another description (Return, or the field
    /// lost the keys with another text in it).
    var descriptionChanged: ((String) -> Void)?
    var replaceRequested: (() -> Void)?
    var showInFinderRequested: (() -> Void)?
    var removeRequested: (() -> Void)?

    private let descriptionField = NSTextField()
    private let fileLabel = NSTextField(labelWithString: "")
    private let replaceButton = NSButton()
    private let finderButton = NSButton()
    private var shownDescription = ""

    /// - Parameters:
    ///   - description: the alternative text of the image.
    ///   - fileName: the name of its file, or its address for an image
    ///     that is no file of the document's folder.
    ///   - canReplace: the document has a file, so a picture can be saved
    ///     beside it, and the image has an address of its own.
    ///   - hasFile: the image is a file that the Finder can show.
    init(description: String, fileName: String, canReplace: Bool, hasFile: Bool) {
        super.init(nibName: nil, bundle: nil)
        shownDescription = description
        descriptionField.stringValue = description
        fileLabel.stringValue = fileName
        replaceButton.isEnabled = canReplace
        finderButton.isEnabled = hasFile
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() {
        func title(_ text: String) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.textColor = .secondaryLabelColor
            label.alignment = .right
            return label
        }
        func button(_ button: NSButton, _ text: String, _ action: Selector) -> NSButton {
            button.title = text
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
            return button
        }
        descriptionField.delegate = self
        descriptionField.lineBreakMode = .byTruncatingTail
        descriptionField.setAccessibilityLabel(NSLocalizedString("Description", comment: "Label of the alternative text field in the image popover"))
        fileLabel.lineBreakMode = .byTruncatingMiddle
        fileLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let fields = NSGridView(views: [
            [title(NSLocalizedString("Description", comment: "Label of the alternative text field in the image popover")), descriptionField],
            [title(NSLocalizedString("File", comment: "Label of the file name in the image popover")), fileLabel],
        ])
        fields.rowSpacing = 8
        fields.columnSpacing = 8
        fields.rowAlignment = .firstBaseline
        fields.column(at: 0).xPlacement = .trailing

        let remove = button(NSButton(), NSLocalizedString("Remove", comment: "Button that removes the image from the document, in the image popover"), #selector(remove(_:)))
        remove.hasDestructiveAction = true
        let buttons = NSStackView(views: [
            button(replaceButton, NSLocalizedString("Replace…", comment: "Button that chooses another file for the image, in the image popover"), #selector(replace(_:))),
            button(finderButton, NSLocalizedString("Show in Finder", comment: "Button that shows the file of the image in the Finder, in the image popover"), #selector(showInFinder(_:))),
            NSView(),
            remove,
        ])
        buttons.orientation = .horizontal
        buttons.spacing = 8

        let stack = NSStackView(views: [fields, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            fields.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28),
            buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28),
            container.widthAnchor.constraint(equalToConstant: 340),
        ])
        view = container
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        // The size that the content needs, for the popover.
        preferredContentSize = view.fittingSize
    }

    /// The description as the field has it now goes to the document, when
    /// it is another one.
    func commitDescription() {
        let text = descriptionField.stringValue
        guard text != shownDescription else { return }
        shownDescription = text
        descriptionChanged?(text)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        commitDescription()
    }

    /// The text of the field is not for the document: Escape, or a
    /// document that changed under the popover.
    func discardDescription() {
        descriptionField.stringValue = shownDescription
    }

    /// Escape in the field takes the typed text back; the popover then
    /// closes as for each Escape.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            discardDescription()
        }
        return false
    }

    @objc private func replace(_ sender: Any?) {
        commitDescription()
        replaceRequested?()
    }

    @objc private func showInFinder(_ sender: Any?) {
        showInFinderRequested?()
    }

    @objc private func remove(_ sender: Any?) {
        removeRequested?()
    }
}
