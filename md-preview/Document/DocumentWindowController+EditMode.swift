//
//  DocumentWindowController+EditMode.swift
//  md-preview
//
//  Entering and leaving edit mode from the toolbar.
//

import Cocoa

extension DocumentWindowController {
    // MARK: - Edit mode

    var mainSplit: MainSplitViewController? {
        documentWindow.contentViewController as? MainSplitViewController
    }

    var isEditing: Bool {
        mainSplit?.isEditingDocument ?? false
    }

    var canToggleEditMode: Bool {
        isEditing || (currentMarkdown != nil && !isReadOnlyDocument)
    }

    /// A document the app downloaded and replaces when it is opened again:
    /// a received share or a release's notes.
    var isReadOnlyDocument: Bool {
        readOnlyReason != nil
    }

    /// Why the document is read-only, for the Edit button and for the
    /// alert after a change that cannot be saved. `nil` for a document
    /// that saves.
    var readOnlyReason: String? {
        if isReceivedShare {
            return NSLocalizedString("Shared documents are read-only", comment: "Edit toolbar item tooltip for a received shared document")
        }
        if isReleaseNotes {
            return NSLocalizedString("Release notes are read-only", comment: "Edit toolbar item tooltip for the release notes document")
        }
        return nil
    }

    var isReleaseNotes: Bool {
        ReleaseNotes.isCachedCopy(currentFileURL)
    }

    /// A document opened from someone else's share link: read-only, because
    /// opening the link again replaces it.
    var isReceivedShare: Bool {
        ShareLinkOpener.isReceivedCopy(currentFileURL)
    }

    /// A received share's folder holds only the document and its images, and
    /// the release notes folder only other versions' notes, so their windows
    /// show the Table of Contents instead of the files.
    func showOutlineForReadOnlyDocument() {
        guard isReadOnlyDocument, let split = mainSplit, split.sidebarMode == .files else { return }
        split.setSidebarMode(.outline, remember: false)
        syncSidebarToolbarState()
    }

    /// The source mode is of the web editor: the native renderer's Edit
    /// mode has it only when that view is on
    /// (`NativeRendererView.hasSourceView`).
    var canToggleSourceMode: Bool {
        isEditing && mainSplit?.formattingEditor?.formattingControls.contains(.sourceMode) == true
    }

    /// True for a format command that the editor of this window has.
    func canFormatMarkdown(_ command: String) -> Bool {
        isEditing && mainSplit?.formattingEditor?.canExec(command) == true
    }

    func formatMarkdown(_ command: String) {
        guard isEditing else { return }
        if command == "link", mainSplit?.formattingEditor?.linkUsesPopover == true {
            _ = showLinkPopoverFromMenu()
            return
        }
        mainSplit?.formattingEditor?.exec(command)
    }

    var hasPendingEditorChanges: Bool {
        hasUnsavedEditorChanges || isEditorCommitInFlight
    }

    func commitPendingEditsForTermination(completion: @escaping (Bool) -> Void) {
        guard isEditing || hasPendingEditorChanges else {
            completion(true)
            return
        }
        requestEndEditing(completion: completion)
    }

    func makeEditItem(willBeInsertedIntoToolbar: Bool) -> NSToolbarItem {
        let edit = NSLocalizedString("Edit", comment: "Edit toolbar item label")
        let image = NSImage(systemSymbolName: "highlighter",
                            accessibilityDescription: edit) ?? NSImage()
        image.isTemplate = true

        let (item, button) = makeToggleButtonItem(identifier: .editDocument,
                                                  image: image,
                                                  label: edit,
                                                  action: #selector(toggleEditAction(_:)))
        item.autovalidates = false

        if willBeInsertedIntoToolbar {
            editButton = button
        }
        applyEditToolbarState(to: button)
        return item
    }

    func updateEditToolbarItem() {
        guard let editButton else { return }
        applyEditToolbarState(to: editButton)
    }

    private func applyEditToolbarState(to button: NSButton) {
        let editing = isEditing
        button.state = editing ? .on : .off
        if editing {
            button.toolTip = NSLocalizedString("Stop editing and return to preview", comment: "Edit toolbar item tooltip while editing")
        } else if let readOnlyReason {
            button.toolTip = readOnlyReason
        } else {
            button.toolTip = NSLocalizedString("Edit document", comment: "Edit toolbar item tooltip")
        }
        button.isEnabled = canToggleEditMode
    }

    @objc private func toggleEditAction(_ sender: Any?) {
        toggleEditMode()
    }

    func applyEditorSourceModeSetting() {
        mainSplit?.editorViewController?.applySourceMode()
        (mainSplit?.formattingEditor as? NativeRendererView)?.applySourceMode()
        updateSourceModeButton()
    }

    func toggleEditMode() {
        if isEditing {
            previewPendingEdits()
        } else {
            // Enter without selecting the toolbar search field. The web
            // editor gets no caret: clicking the document focuses it. The
            // native view starts with a caret at the top of what shows.
            window?.makeFirstResponder(nil)
            enterEditMode()
        }
    }
}
