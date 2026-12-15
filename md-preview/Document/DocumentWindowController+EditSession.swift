//
//  DocumentWindowController+EditSession.swift
//  md-preview
//
//  The edit session engine: commit, conflicts, table edits, persistence.
//

import Cocoa
import UniformTypeIdentifiers

extension DocumentWindowController {
    func enterEditMode(autofocus: Bool = false) {
        guard let split = mainSplit, !split.isEditingDocument, !isReadOnlyDocument,
              let markdown = editorDraftMarkdown ?? currentMarkdown else {
            NSSound.beep()
            return
        }

        // Typing in a blank loading window makes it the reader's; its
        // download opens elsewhere.
        releaseDownloadPlaceholder()
        split.updateInspectorSelection(nil)

        // With the native renderer, its view is the editor: it has the
        // document already. The web editor comes in for the web renderer.
        var native = split.enterNativeEditMode()
        // A window with no file has no page yet (`display` renders only a
        // file), and the native view comes with a render.
        if native == nil, currentFileURL == nil, RendererSetting.current == .native {
            renderCurrentDocument(text: markdown, fileURL: nil)
            native = split.enterNativeEditMode()
        }
        let editor: any DocumentEditor
        if let native {
            editor = native
        } else {
            // Edit the complete source. Frontmatter is stripped only by
            // the read-only renderer; the editor must expose and
            // preserve it.
            editor = split.enterEditMode(
                markdown: markdown,
                assetBaseURL: currentFileURL?.deletingLastPathComponent(),
                autofocus: autofocus
            )
        }
        invalidateInspectorRefresh()
        split.onLiveMetadataNeedsRefresh = { [weak self, weak editor] in
            guard let self, let editor else { return }
            self.scheduleInspectorRefresh(from: editor)
        }
        editor.cancelRequested = { [weak self] in
            self?.previewPendingEdits()
        }
        editor.contentDidChange = { [weak self, weak editor] in
            guard let self, let editor else { return }
            self.editorContentDidChange(in: editor)
        }
        beginEditorBaseline()
        guard let web = editor as? EditorViewController else {
            // The view takes the keys, so Escape leaves Edit mode also
            // before a click, and it has a caret at the top of what
            // shows, so the reader types with no click first.
            documentWindow.makeFirstResponder(native)
            native?.placeCaretInView()
            // The bar has the controls that the native view has commands
            // for. Its view gives no text of the selection.
            showEditAccessory()
            native?.formattingDidChange = { [weak self] heading, commands, _ in
                self?.updateFormattingSelection(heading: heading, commands: commands)
            }
            updateEditToolbarItem()
            return
        }
        web.formattingDidChange = { [weak self] heading, commands, selection in
            self?.updateFormattingSelection(heading: heading, commands: commands)
            self?.mainSplit?.updateInspectorSelection(selection)
        }
        web.pasteImageRequested = { [weak self] from, to in
            self?.pasteImage(at: from, replacing: to)
        }
        web.imageClicked = { [weak self] url in
            self?.renameImage(at: url)
        }
        showEditAccessory()
        updateEditToolbarItem()
    }

    /// The text on disk that the edits of this session are compared with.
    private func beginEditorBaseline() {
        if editorBaselineMarkdown == nil {
            editorBaselineMarkdown = currentMarkdown
            editorChangeRevision = 0
            hasUnsavedEditorChanges = false
        }
    }

    /// The reader changed the text in an editor.
    private func editorContentDidChange(in editor: any DocumentEditor) {
        editorChangeRevision += 1
        pendingInspectorComputation?.cancel()
        hasUnsavedEditorChanges = true
        stopAutoSaveTimer()
        startAutoSaveTimerIfNeeded()
        scheduleInspectorRefresh(from: editor)
    }

    /// Throttle editor snapshots and refresh only the currently visible panes.
    private func scheduleInspectorRefresh(from editor: any DocumentEditor) {
        guard pendingInspectorRefresh == nil,
              let split = mainSplit,
              split.isInspectorVisible || split.showsOutline else { return }
        let sessionID = inspectorRefreshSessionID
        let work = DispatchWorkItem { [weak self, weak editor] in
            guard let self else { return }
            self.pendingInspectorRefresh = nil
            guard let editor,
                  self.inspectorRefreshSessionID == sessionID,
                  self.mainSplit?.documentEditor === editor else { return }

            let revision = self.editorChangeRevision
            let fileURL = self.currentFileURL
            // An editor that has the outline with no parse (the native
            // one): with only the outline open, no text is fetched.
            let outline = self.mainSplit?.showsOutline == true ? editor.currentOutline() : nil
            if let outline, self.mainSplit?.isInspectorVisible != true {
                self.mainSplit?.applyLiveSidebarUpdates(outline: outline, metadata: nil, fileURL: fileURL)
                return
            }
            editor.fetchMarkdown { [weak self, weak editor] markdown in
                guard let self, let editor, let markdown,
                      self.inspectorRefreshSessionID == sessionID,
                      self.editorChangeRevision == revision,
                      self.currentFileURL == fileURL,
                      self.mainSplit?.documentEditor === editor else { return }
                self.computeVisibleSidebars(markdown: markdown, fileURL: fileURL,
                                            revision: revision, sessionID: sessionID,
                                            outline: outline)
            }
        }
        pendingInspectorRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.inspectorRefreshInterval, execute: work)
    }

    /// Parse immutable editor text off the main thread; touch UI only when the
    /// result still belongs to the active revision, file, and editing session.
    /// `outline`: the editor's own, which takes the place of a parse.
    private func computeVisibleSidebars(markdown: String, fileURL: URL?,
                                        revision: Int, sessionID: UUID,
                                        outline known: [TOCItem]?) {
        guard let split = mainSplit else { return }
        let needsOutline = split.showsOutline
        let needsMetadata = split.isInspectorVisible
        guard needsOutline || needsMetadata else { return }

        pendingInspectorComputation?.cancel()
        let work = DispatchWorkItem { @Sendable [weak self] in
            let outline = needsOutline ? known ?? MarkdownTOC.parse(markdown) : nil
            let metadata = needsMetadata ? DocumentMetadata.make(url: fileURL, markdown: markdown) : nil
            DispatchQueue.main.async {
                guard let self,
                      self.inspectorRefreshSessionID == sessionID,
                      self.editorChangeRevision == revision,
                      self.currentFileURL == fileURL,
                      self.mainSplit?.documentEditor != nil else { return }
                self.mainSplit?.applyLiveSidebarUpdates(
                    outline: outline, metadata: metadata, fileURL: fileURL
                )
            }
        }
        pendingInspectorComputation = work
        inspectorComputationQueue.async(execute: work)
    }

    /// The file URL changed while editing; invalidate old-URL work and read the live editor again.
    func refreshInspectorAfterRename() {
        guard let editor = mainSplit?.documentEditor else { return }
        invalidateInspectorRefresh()
        scheduleInspectorRefresh(from: editor)
    }

    private func invalidateInspectorRefresh() {
        pendingInspectorRefresh?.cancel()
        pendingInspectorRefresh = nil
        pendingInspectorComputation?.cancel()
        pendingInspectorComputation = nil
        // Also invalidates any WKWebView fetch or background calculation in flight.
        inspectorRefreshSessionID = UUID()
    }

    /// Switches to preview without resolving the editing session. The preview
    /// renders the in-memory source, while the disk baseline is kept for a
    /// later Save or close decision.
    func previewPendingEdits() {
        guard let split = mainSplit, let editor = split.documentEditor else { return }
        editor.fetchMarkdown { [weak self] markdown in
            guard let self, let markdown else {
                NSSound.beep()
                return
            }
            self.editorDraftMarkdown = markdown
            self.currentMarkdown = markdown
            self.hasUnsavedEditorChanges = markdown != self.editorBaselineMarkdown
            if !self.hasUnsavedEditorChanges {
                self.editorDraftMarkdown = nil
                self.editorBaselineMarkdown = nil
            }
            if let url = self.currentFileURL {
                self.markdownDocument?.replaceContents(markdown: markdown, fileURL: url)
            } else {
                self.markdownDocument?.replaceContents(markdown: markdown)
            }
            // exitEditMode(rerender: true) renders the pending markdown once
            // the editor's scroll anchor has been captured; rendering here as
            // well raced the anchor hand-off and re-laid the preview out
            // twice, which showed as jitter during the mode switch. The
            // formatting accessory likewise stays mounted until the overlay
            // is hidden — removing it earlier reflows the content area in
            // the middle of the visibility swap.
            self.exitEditMode(rerender: true,
                              preserveUnsavedChanges: true,
                              hidesAccessoryAfterSwap: true) {}
        }
    }

    private func saveUntitledMarkdown(
        _ text: String,
        completion: @escaping (EditedMarkdownSaveResult) -> Void
    ) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.allowsOtherFileTypes = false
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "Untitled.md"
        panel.message = NSLocalizedString(
            "Choose a name and location for the new Markdown file.",
            comment: "New Markdown file panel prompt"
        )
        panel.prompt = NSLocalizedString("Save", comment: "Untitled Markdown file save panel button")
        panel.beginSheetModal(for: documentWindow) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else {
                completion(.cancelled)
                return
            }
            guard self.write(text, to: url) else {
                completion(.cancelled)
                return
            }

            self.currentFileURL = url
            self.documentWindow.title = url.lastPathComponent
            self.markdownDocument?.replaceContents(markdown: text, fileURL: url)
            self.mainSplit?.openFileURLDidChange(url, markdown: text)
            self.resetAutoSaveFeedback()
            self.refreshOpenWithItem()
            self.refreshOpenInLLMItem()
            self.refreshOpenActionsItem()
            self.updateEditToolbarItem()
            self.startWatching(url)
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
            completion(.saved)
        }
    }

    func requestEndEditing(
        keepAccessoryMounted: Bool = false,
        completion: ((Bool) -> Void)? = nil
    ) {
        let finish: (Bool) -> Void = { [weak self] success in
            if success, !keepAccessoryMounted {
                self?.dismissEditChrome()
            }
            completion?(success)
        }
        resolveUnsavedEdits { [weak self] resolution in
            guard let self else {
                finish(false)
                return
            }
            switch resolution {
            case .save:
                self.commitEdits(exitAfter: true, completion: finish)
            case .discard:
                self.exitEditModeWithoutSaving {
                    finish(true)
                }
            case .cancel:
                finish(false)
            }
        }
    }

    private func resolveUnsavedEdits(
        completion: @escaping (UnsavedEditResolution) -> Void
    ) {
        guard hasUnsavedEditorChanges || isEditorCommitInFlight else {
            completion(.discard)
            return
        }

        // If an explicit ⌘S is already running, let that request finish
        // instead of presenting a second decision on top of it.
        if isEditorCommitInFlight {
            commitEdits(exitAfter: false) { success in
                completion(success ? .discard : .cancel)
            }
            return
        }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = NSLocalizedString(
            "Do you want to save your changes?",
            comment: "Unsaved changes alert title"
        )
        let fileName = currentFileURL?.lastPathComponent
            ?? NSLocalizedString("this document", comment: "Fallback document name in alerts")
        alert.informativeText = String(
            format: NSLocalizedString(
                "Your changes to %@ will be lost if you don’t save them.",
                comment: "Unsaved changes alert message"
            ),
            fileName
        )
        alert.addButton(withTitle: NSLocalizedString("Save", comment: "Alert button"))
        alert.addButton(withTitle: NSLocalizedString("Cancel", comment: "Alert button"))
        alert.addButton(withTitle: NSLocalizedString("Don’t Save", comment: "Alert button"))
        alert.beginSheetModal(for: documentWindow) { response in
            switch response {
            case .alertFirstButtonReturn:
                completion(.save)
            case .alertThirdButtonReturn:
                completion(.discard)
            default:
                completion(.cancel)
            }
        }
    }

    private func exitEditModeWithoutSaving(completion: @escaping () -> Void) {
        var shouldRerender = false
        if let baseline = editorBaselineMarkdown {
            currentMarkdown = baseline
            if let url = currentFileURL {
                markdownDocument?.replaceContents(markdown: baseline, fileURL: url)
            }
            shouldRerender = true
        }
        if case let .modified(externalMarkdown) = diskFileState(
            for: currentFileURL,
            expectedMarkdown: editorBaselineMarkdown ?? currentMarkdown
        ) {
            currentMarkdown = externalMarkdown
            if let url = currentFileURL {
                markdownDocument?.replaceContents(markdown: externalMarkdown, fileURL: url)
            }
            shouldRerender = true
        }
        editorDraftMarkdown = nil
        editorBaselineMarkdown = nil
        hasUnsavedEditorChanges = false
        exitEditMode(rerender: shouldRerender, completion: completion)
    }

    /// Serializes the editor, writes the file if the content changed, and
    /// optionally returns to the preview. Stays in edit mode when the save
    /// fails so no edits are lost. `completion(false)` means the commit
    /// did not go through.
    func commitEdits(exitAfter: Bool, completion: ((Bool) -> Void)? = nil) {
        pendingCommitShouldExit = pendingCommitShouldExit || exitAfter
        if let completion {
            pendingCommitCompletions.append(completion)
        }
        guard !isEditorCommitInFlight else {
            pendingEditorCommitRequested = true
            return
        }
        performPendingEditorCommit()
    }

    private func performPendingEditorCommit() {
        let exitAfter = pendingCommitShouldExit
        pendingCommitShouldExit = false
        guard let split = mainSplit else {
            finishEditorCommit(success: false)
            return
        }
        if !isEditing, let body = editorDraftMarkdown {
            performPendingEditorCommit(body: body, editor: nil, exitAfter: exitAfter)
            return
        }
        guard let editor = split.documentEditor else {
            // No editor and no draft to take the text from: with edits
            // that are not saved, that is no save.
            finishEditorCommit(success: !hasUnsavedEditorChanges)
            return
        }
        let revision = editorChangeRevision
        isEditorCommitInFlight = true
        editor.fetchMarkdown { [weak self] body in
            guard let self else {
                return
            }
            guard let body else {
                NSSound.beep()
                self.finishEditorCommit(success: false)
                return
            }
            self.performPendingEditorCommit(body: body, editor: editor,
                                            revision: revision, exitAfter: exitAfter)
        }
    }

    private func performPendingEditorCommit(body: String,
                                            editor: (any DocumentEditor)?,
                                            revision: Int? = nil,
                                            exitAfter: Bool) {
        isEditorCommitInFlight = true
        if currentFileURL == nil {
            saveUntitledMarkdown(body) { result in
                self.handleEditedMarkdownSaveResult(result,
                                                    body: body,
                                                    editor: editor,
                                                    revision: revision,
                                                    exitAfter: exitAfter)
            }
            return
        }

        let baseline = editorBaselineMarkdown ?? currentMarkdown
        let diskState = diskFileState(for: currentFileURL,
                                      expectedMarkdown: baseline)
        let hasLocalChanges = body != baseline

        if !hasLocalChanges, case let .modified(externalMarkdown) = diskState {
            // Nothing local needs preserving, so adopt the newer disk
            // version without presenting a needless conflict dialog.
            adoptExternalMarkdown(externalMarkdown,
                                  editor: editor,
                                  exitAfter: exitAfter)
            return
        }

        guard hasUnsavedEditorChanges, hasLocalChanges else {
            if revision == nil || revision == editorChangeRevision {
                hasUnsavedEditorChanges = false
            }
            switch diskState {
            case .unchanged:
                completeSuccessfulEditorCommit(exitAfter: exitAfter,
                                               rerender: false)
            case .modified:
                // Handled above.
                break
            case .missing, .unreadable:
                saveEditedMarkdown(body, diskState: diskState) { result in
                    self.handleEditedMarkdownSaveResult(result,
                                                        body: body,
                                                        editor: editor,
                                                        revision: revision,
                                                        exitAfter: exitAfter)
                }
            }
            return
        }
        saveEditedMarkdown(body, diskState: diskState) { result in
            self.handleEditedMarkdownSaveResult(result,
                                                body: body,
                                                editor: editor,
                                                revision: revision,
                                                exitAfter: exitAfter)
        }
    }

    private func handleEditedMarkdownSaveResult(_ result: EditedMarkdownSaveResult,
                                                body: String,
                                                editor: (any DocumentEditor)?,
                                                revision: Int?,
                                                exitAfter: Bool) {
        switch result {
        case .saved:
            currentMarkdown = body
            if let url = currentFileURL {
                markdownDocument?.replaceContents(markdown: body, fileURL: url)
            }
            editorDraftMarkdown = nil
            editorBaselineMarkdown = isEditing && !exitAfter ? body : nil
            if revision == nil || revision == editorChangeRevision {
                hasUnsavedEditorChanges = false
            }
            // Refresh on successful writes as well, so on-disk size and
            // modification time advance even when edit mode stays open.
            if revision == nil || revision == editorChangeRevision {
                // The editor's own outline, as after each key (the native
                // one has the texts of its page); none for the web editor.
                computeVisibleSidebars(markdown: body, fileURL: currentFileURL,
                                       revision: editorChangeRevision,
                                       sessionID: inspectorRefreshSessionID,
                                       outline: mainSplit?.showsOutline == true ? mainSplit?.documentEditor?.currentOutline() : nil)
            }
            completeSuccessfulEditorCommit(exitAfter: exitAfter, rerender: true)
        case let .reloaded(externalMarkdown):
            adoptExternalMarkdown(externalMarkdown,
                                  editor: editor,
                                  exitAfter: exitAfter)
        case .cancelled:
            finishEditorCommit(success: false)
        }
    }

    func adoptExternalMarkdown(_ markdown: String,
                              editor: (any DocumentEditor)?,
                              exitAfter: Bool) {
        invalidateInspectorRefresh()
        currentMarkdown = markdown
        editorDraftMarkdown = nil
        editorBaselineMarkdown = isEditing && !exitAfter ? markdown : nil
        editorChangeRevision = 0
        hasUnsavedEditorChanges = false
        if let url = currentFileURL {
            markdownDocument?.replaceContents(markdown: markdown, fileURL: url)
            if !exitAfter {
                renderCurrentDocument(text: markdown, fileURL: url)
            }
        }
        if !exitAfter {
            editor?.load(
                markdown: markdown,
                assetBaseURL: currentFileURL?.deletingLastPathComponent()
            )
        }
        completeSuccessfulEditorCommit(exitAfter: exitAfter, rerender: true)
    }

    private func completeSuccessfulEditorCommit(exitAfter: Bool, rerender: Bool) {
        if hasUnsavedEditorChanges {
            if exitAfter {
                pendingCommitShouldExit = true
            }
            finishEditorCommit(success: true)
            return
        }
        guard exitAfter else {
            finishEditorCommit(success: true)
            return
        }
        exitEditMode(rerender: rerender) { [weak self] in
            self?.finishEditorCommit(success: true)
        }
    }

    private func finishEditorCommit(success: Bool) {
        isEditorCommitInFlight = false
        if pendingEditorCommitRequested {
            pendingEditorCommitRequested = false
            isPerformingAutomaticSave = false
            performPendingEditorCommit()
            return
        }
        if success,
           pendingCommitShouldExit
            || (hasUnsavedEditorChanges && !isPerformingAutomaticSave) {
            startAutoSaveTimerIfNeeded()
            performPendingEditorCommit()
            return
        }

        if hasUnsavedEditorChanges {
            startAutoSaveTimerIfNeeded()
        } else {
            stopAutoSaveTimer()
        }

        pendingEditorCommitRequested = false
        pendingCommitShouldExit = false
        let completions = pendingCommitCompletions
        pendingCommitCompletions.removeAll()
        for completion in completions {
            completion(success)
        }
    }

    private func exitEditMode(rerender: Bool,
                              preserveUnsavedChanges: Bool = false,
                              hidesAccessoryAfterSwap: Bool = false,
                              completion: @escaping () -> Void) {
        guard let split = mainSplit else {
            completion()
            return
        }
        split.updateInspectorSelection(nil)
        split.documentEditor?.contentDidChange = nil
        split.documentEditor?.cancelRequested = nil
        split.formattingEditor?.formattingDidChange = nil
        split.editorViewController?.pasteImageRequested = nil
        split.editorViewController?.imageClicked = nil
        invalidateInspectorRefresh()
        split.onLiveMetadataNeedsRefresh = nil
        documentWindow.makeFirstResponder(nil)
        let overlayHidden: @MainActor () -> Void = { [weak self] in
            if hidesAccessoryAfterSwap { self?.dismissEditChrome() }
            else { self?.updateEditToolbarItem() }
        }
        split.exitEditMode(waitForPreviewRender: rerender,
                           renderPreview: { [weak self] in
            guard rerender, let self, let markdown = self.currentMarkdown else { return }
            self.renderCurrentDocument(text: markdown, fileURL: self.currentFileURL)
        }, overlayHidden: overlayHidden) { [weak self] in
            guard let self else {
                completion()
                return
            }
            if !preserveUnsavedChanges {
                self.hasUnsavedEditorChanges = false
            }
            if self.editBar == nil {
                self.updateEditToolbarItem()
            }
            completion()
        }
    }

    func diskFileState(for url: URL?, expectedMarkdown: String?) -> DiskFileState {
        guard let url, let expectedMarkdown else { return .unreadable }
        do {
            let diskMarkdown = try String(contentsOf: url, encoding: .utf8)
            return diskMarkdown == expectedMarkdown ? .unchanged : .modified(diskMarkdown)
        } catch {
            return FileManager.default.fileExists(atPath: url.path) ? .unreadable : .missing
        }
    }

    func saveEditedMarkdown(_ text: String,
                            diskState: DiskFileState,
                            completion: @escaping (EditedMarkdownSaveResult) -> Void) {
        guard let url = currentFileURL, !isReadOnlyDocument else {
            completion(.cancelled)
            return
        }
        if isPerformingAutomaticSave {
            guard case .unchanged = diskState else {
                completion(.cancelled)
                return
            }
        }
        switch diskState {
        case .unchanged:
            persistEditedMarkdown(text, to: url, completion: completion)
        case let .modified(externalMarkdown):
            presentExternalEditConflict(localMarkdown: text,
                                        externalMarkdown: externalMarkdown,
                                        fileURL: url,
                                        completion: completion)
        case .missing:
            presentUnavailableFileConflict(localMarkdown: text,
                                           fileURL: url,
                                           reason: NSLocalizedString(
                                               "The file was removed while it was open.",
                                               comment: "Unavailable file conflict reason"
                                           ),
                                           overwriteTitle: NSLocalizedString(
                                               "Recreate File",
                                               comment: "Unavailable file conflict button"
                                           ),
                                           completion: completion)
        case .unreadable:
            presentUnavailableFileConflict(localMarkdown: text,
                                           fileURL: url,
                                           reason: NSLocalizedString(
                                               "The file could not be read to verify that it is unchanged.",
                                               comment: "Unavailable file conflict reason"
                                           ),
                                           overwriteTitle: NSLocalizedString(
                                               "Save Anyway",
                                               comment: "Unavailable file conflict button"
                                           ),
                                           completion: completion)
        }
    }

    func toggleTaskCheckbox(onLine sourceLine: Int, checked: Bool) {
        guard let baseline = currentMarkdown,
              let updated = TaskCheckboxSource.settingChecked(
                checked, onLine: sourceLine, in: baseline
              ) else {
            rerenderCurrentPreview()
            return
        }
        saveReadModeChange(updated)
    }

    /// Saves the document after a control of the page changed it in Read
    /// mode (a click on a task, another language of a code block, an edit
    /// of a table): `updated` is all of its text now.
    func saveReadModeChange(_ updated: String) {
        guard !isEditing, let baseline = currentMarkdown, updated != baseline else {
            rerenderCurrentPreview()
            return
        }
        // The page allows the change in each document; one that is
        // read-only says so here, and shows its text again.
        if let readOnlyReason {
            rerenderCurrentPreview()
            let alert = NSAlert()
            alert.messageText = readOnlyReason
            alert.beginSheetModal(for: documentWindow)
            return
        }
        // A document with no file yet: the change stays in its draft, as
        // the text of Edit Mode does, and Save writes it (with the panel).
        guard currentFileURL != nil else {
            editorDraftMarkdown = updated
            currentMarkdown = updated
            hasUnsavedEditorChanges = true
            markdownDocument?.replaceContents(markdown: updated)
            // The preview keeps the text that it shows for a change of the
            // renderer and for export: it must be the draft.
            renderCurrentDocument(text: updated, fileURL: nil)
            return
        }

        let diskState = diskFileState(for: currentFileURL, expectedMarkdown: baseline)
        saveEditedMarkdown(updated, diskState: diskState) { [weak self] result in
            guard let self else { return }
            let markdown: String
            switch result {
            case .saved:
                markdown = updated
            case let .reloaded(externalMarkdown):
                markdown = externalMarkdown
            case .cancelled:
                self.rerenderCurrentPreview()
                return
            }
            // Read Mode can be previewing an unsaved editor draft. A saved or
            // reloaded result replaces that session, including its disk baseline.
            self.editorDraftMarkdown = nil
            self.editorBaselineMarkdown = nil
            self.editorChangeRevision = 0
            self.hasUnsavedEditorChanges = false
            self.currentMarkdown = markdown
            if let url = self.currentFileURL {
                self.markdownDocument?.replaceContents(markdown: markdown, fileURL: url)
                self.renderCurrentDocument(text: markdown, fileURL: url)
            }
        }
    }

    func rerenderCurrentPreview() {
        guard let url = currentFileURL, let markdown = currentMarkdown else { return }
        renderCurrentDocument(text: markdown, fileURL: url)
    }

    private func presentExternalEditConflict(
        localMarkdown: String,
        externalMarkdown: String,
        fileURL: URL,
        completion: @escaping (EditedMarkdownSaveResult) -> Void
    ) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = NSLocalizedString(
            "This document changed on disk",
            comment: "External edit conflict alert title"
        )
        alert.informativeText = String(
            format: NSLocalizedString(
                "Another app changed %@. Cancel keeps your changes unsaved. Choose which version to keep.",
                comment: "External edit conflict alert message"
            ),
            fileURL.lastPathComponent
        )
        alert.addButton(withTitle: NSLocalizedString("Keep My Changes", comment: "Conflict alert button"))
        alert.addButton(withTitle: NSLocalizedString("Reload from Disk", comment: "Conflict alert button"))
        alert.addButton(withTitle: NSLocalizedString("Cancel", comment: "Alert button"))
        alert.beginSheetModal(for: documentWindow) { [weak self] response in
            guard let self,
                  self.currentFileURL?.standardizedFileURL == fileURL.standardizedFileURL else {
                completion(.cancelled)
                return
            }
            switch response {
            case .alertFirstButtonReturn:
                self.persistEditedMarkdown(localMarkdown, to: fileURL, completion: completion)
            case .alertSecondButtonReturn:
                // The sheet may remain open while another editor writes
                // again. Reload the latest bytes instead of the snapshot
                // captured when the conflict was first detected.
                if let latestMarkdown = try? String(contentsOf: fileURL, encoding: .utf8) {
                    completion(.reloaded(latestMarkdown))
                } else {
                    completion(.reloaded(externalMarkdown))
                }
            default:
                completion(.cancelled)
            }
        }
    }

    private func presentUnavailableFileConflict(
        localMarkdown: String,
        fileURL: URL,
        reason: String,
        overwriteTitle: String,
        completion: @escaping (EditedMarkdownSaveResult) -> Void
    ) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = NSLocalizedString(
            "Unable to verify the document on disk",
            comment: "Unavailable file conflict alert title"
        )
        alert.informativeText = String(
            format: NSLocalizedString(
                "%@ Cancel keeps your changes unsaved.",
                comment: "Unavailable file conflict alert message"
            ),
            reason
        )
        alert.addButton(withTitle: overwriteTitle)
        alert.addButton(withTitle: NSLocalizedString("Cancel", comment: "Alert button"))
        alert.beginSheetModal(for: documentWindow) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn,
                  self.currentFileURL?.standardizedFileURL == fileURL.standardizedFileURL else {
                completion(.cancelled)
                return
            }
            self.persistEditedMarkdown(localMarkdown, to: fileURL, completion: completion)
        }
    }

    private func persistEditedMarkdown(
        _ text: String,
        to url: URL,
        completion: @escaping (EditedMarkdownSaveResult) -> Void
    ) {
        // Conflict and permission sheets can outlive a rename or navigation.
        // Never recreate the old path or apply its result to another document.
        guard currentFileURL?.standardizedFileURL == url.standardizedFileURL else {
            completion(.cancelled)
            return
        }
        if write(text, to: url) {
            completion(.saved)
            return
        }
        guard !isPerformingAutomaticSave else {
            completion(.cancelled)
            return
        }
        // Sandbox denied the write — the file came in through the read-only
        // filesystem exception (folder navigator) rather than a user-selected
        // grant. A save panel pointed at the same file converts the user's
        // confirmation into a read-write grant.
        let panel = NSSavePanel()
        panel.directoryURL = url.deletingLastPathComponent()
        panel.nameFieldStringValue = url.lastPathComponent
        panel.message = NSLocalizedString(
            "Markdown Preview needs your permission to save this file.",
            comment: "Save panel permission message"
        )
        panel.beginSheetModal(for: documentWindow) { [weak self] response in
            guard let self, response == .OK, let chosen = panel.url,
                  self.currentFileURL?.standardizedFileURL == url.standardizedFileURL else {
                completion(.cancelled)
                return
            }
            let ok = self.write(text, to: chosen)
            if ok, chosen.standardizedFileURL != url.standardizedFileURL {
                // Saved under a different name — follow the new file.
                self.handleRename(to: chosen)
            }
            completion(ok ? .saved : .cancelled)
        }
    }

    private func write(_ text: String, to url: URL) -> Bool {
        // Atomic first (safe against partial writes); a file-scoped sandbox
        // grant can deny the temp-file rename, so fall back to in-place.
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            do {
                try text.write(to: url, atomically: false, encoding: .utf8)
                return true
            } catch {
                return false
            }
        }
    }
}
