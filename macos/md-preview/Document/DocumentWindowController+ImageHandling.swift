//
//  DocumentWindowController+ImageHandling.swift
//  Markdown Preview
//

import AppKit
import UniformTypeIdentifiers

extension DocumentWindowController {
    func pasteImage(at from: Int, replacing to: Int) {
        guard isEditing,
              let markdownURL = currentFileURL,
              let editor = mainSplit?.editorViewController else { return }
        guard let data = pngData(from: .general) else {
            presentImageError(
                NSError(domain: "MarkdownPreview.ImagePaste", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: NSLocalizedString(
                        "The clipboard does not contain an image.",
                        comment: "Image paste error"
                    )
                ])
            )
            return
        }

        insertImage(data, forMarkdownFile: markdownURL, editor: editor, from: from, to: to)
    }

    /// Inserts the image on `pasteboard` at the selection, as a paste does.
    /// False when the pasteboard has no image or no document can take it.
    func insertImage(from pasteboard: NSPasteboard) -> Bool {
        guard isEditing,
              let markdownURL = currentFileURL,
              let editor = mainSplit?.editorViewController,
              let data = pngData(from: pasteboard) else { return false }
        editor.fetchLinkSelection(expandingLink: false) { [weak self] selection in
            // The selection arrives later: another file can be open by then.
            guard let self, self.isEditing,
                  self.currentFileURL?.standardizedFileURL == markdownURL.standardizedFileURL else { return }
            guard let selection else {
                self.presentImageError(
                    NSError(domain: "MarkdownPreview.ImagePaste",
                            code: 4,
                            userInfo: [NSLocalizedDescriptionKey: NSLocalizedString(
                                "The pasted image could not be inserted into the document.",
                                comment: "Image paste insertion error"
                            )])
                )
                return
            }
            self.insertImage(data,
                             forMarkdownFile: markdownURL,
                             editor: editor,
                             from: selection.from,
                             to: selection.to)
        }
        return true
    }

    /// Saves the image beside the Markdown file and inserts its link; asks
    /// for access to the folder when the sandbox refuses the save.
    private func insertImage(_ data: Data,
                             forMarkdownFile markdownURL: URL,
                             editor: EditorViewController,
                             from: Int,
                             to: Int) {
        do {
            try insertPastedImage(data,
                                  forMarkdownFile: markdownURL,
                                  editor: editor,
                                  from: from,
                                  to: to)
        } catch {
            presentImagePermissionPanel(data,
                                        markdownURL: markdownURL,
                                        editor: editor,
                                        from: from,
                                        to: to)
        }
    }

    private func insertPastedImage(_ data: Data,
                                   forMarkdownFile markdownURL: URL,
                                   editor: EditorViewController,
                                   from: Int,
                                   to: Int) throws {
        let imageURL = try MarkdownAssetResolution.savePastedImage(
            data,
            forMarkdownFile: markdownURL
        )
        guard let relativePath = MarkdownAssetResolution.markdownPath(
            for: imageURL,
            from: markdownURL
        ) else {
            try? FileManager.default.removeItem(at: imageURL)
            throw NSError(domain: "MarkdownPreview.ImagePaste",
                          code: 2,
                          userInfo: [NSLocalizedDescriptionKey: NSLocalizedString(
                              "The pasted image could not be placed next to the Markdown file.",
                              comment: "Image paste destination error"
                          )])
        }
        let label = imageURL.deletingPathExtension().lastPathComponent
        editor.insertMarkdown(
            "![\(label)](\(relativePath))",
            from: from,
            to: to
        ) { [weak self] inserted in
            guard inserted else {
                try? FileManager.default.removeItem(at: imageURL)
                self?.presentImageError(
                    NSError(domain: "MarkdownPreview.ImagePaste",
                            code: 4,
                            userInfo: [NSLocalizedDescriptionKey: NSLocalizedString(
                                "The pasted image could not be inserted into the document.",
                                comment: "Image paste insertion error"
                            )])
                )
                return
            }
            guard let self else { return }
            self.hasUnsavedEditorChanges = true
            self.commitEdits(exitAfter: false)
        }
    }

    private func presentImagePermissionPanel(_ data: Data,
                                             markdownURL: URL,
                                             editor: EditorViewController,
                                             from: Int,
                                             to: Int) {
        askForFolder(of: markdownURL, message: NSLocalizedString(
            "Choose the folder containing this Markdown file to save the pasted image.",
            comment: "Image paste permission message"
        )) { [weak self] in
            guard let self else { return }
            do {
                try self.insertPastedImage(data,
                                           forMarkdownFile: markdownURL,
                                           editor: editor,
                                           from: from,
                                           to: to)
            } catch {
                self.presentImageError(error)
            }
        }
    }

    /// The sandbox refused to save a picture beside a Markdown file: the
    /// reader gives the folder of that file. `granted` runs when the
    /// reader chose that folder, and `refused` when the reader chose none
    /// or another one (which shows an error).
    private func askForFolder(of markdownURL: URL, message: String,
                              refused: @escaping () -> Void = {}, granted: @escaping () -> Void) {
        let parentDirectory = markdownURL.deletingLastPathComponent().standardizedFileURL
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = parentDirectory
        panel.message = message
        panel.beginSheetModal(for: documentWindow) { [weak self] response in
            guard let self, response == .OK, let chosen = panel.url else {
                refused()
                return
            }
            guard chosen.standardizedFileURL == parentDirectory else {
                self.presentImageError(
                    NSError(domain: "MarkdownPreview.ImagePaste",
                            code: 3,
                            userInfo: [NSLocalizedDescriptionKey: NSLocalizedString(
                                "Choose the folder containing this Markdown file.",
                                comment: "Image paste folder validation error"
                            )])
                )
                refused()
                return
            }
            granted()
        }
    }

    /// The reader chooses an image file for an image of the document
    /// (the native page's image popover). A copy goes to the pictures
    /// folder beside the Markdown file, as a pasted image does, and
    /// `completion` gets its address for the Markdown; `nil` when the
    /// reader chose none or the copy could not be made.
    func chooseReplacementImage(_ completion: @escaping (String?) -> Void) {
        guard let markdownURL = currentFileURL else {
            completion(nil)
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        panel.message = NSLocalizedString(
            "Choose an image to show in place of this one.",
            comment: "Message of the file chooser that replaces an image of the document"
        )
        panel.beginSheetModal(for: documentWindow) { [weak self] response in
            guard let self, response == .OK, let chosen = panel.url else {
                completion(nil)
                return
            }
            self.copyReplacementImage(chosen, markdownURL: markdownURL, asksForFolder: true, completion)
        }
    }

    private func copyReplacementImage(_ chosen: URL, markdownURL: URL, asksForFolder: Bool,
                                      _ completion: @escaping (String?) -> Void) {
        do {
            let imageURL = try MarkdownAssetResolution.saveImageFile(copyOf: chosen, forMarkdownFile: markdownURL)
            completion(MarkdownAssetResolution.markdownPath(for: imageURL, from: markdownURL))
        } catch {
            guard asksForFolder, Self.sandboxRefused(error) else {
                presentImageError(error)
                completion(nil)
                return
            }
            // The sandbox refused the copy: the reader gives the folder
            // of the document, as for a pasted image.
            askForFolder(of: markdownURL, message: NSLocalizedString(
                "Choose the folder containing this Markdown file to save the image.",
                comment: "Message of the folder chooser when a replaced image cannot be saved"
            ), refused: { completion(nil) }) { [weak self] in
                self?.copyReplacementImage(chosen, markdownURL: markdownURL, asksForFolder: false, completion)
            }
        }
    }

    /// The native page pastes pictures: the picture of `pasteboard`, or
    /// each image file of it, is saved in the pictures folder beside the
    /// Markdown file, as the web editor saves a pasted picture. `insert`
    /// gets the Markdown of each image and says if the page took it: the
    /// document is then saved at once, as after a paste in the web
    /// editor, so that a picture file has its image in the file of the
    /// document. The files of images that the page did not take go again.
    /// Nothing is saved for a document with no file.
    func savePastedImages(from pasteboard: NSPasteboard, insert: @escaping ([String]) -> Bool) {
        guard let markdownURL = currentFileURL else {
            NSSound.beep()
            return
        }
        // Image files that were copied in Finder: the files themselves,
        // each in its own format. The picture that the pasteboard has for
        // them is the icon of a file.
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]) as? [URL] ?? []
        let pictures: [PastedPicture]
        if !files.isEmpty {
            pictures = files.map { .file($0) }
        } else if let data = pngData(from: pasteboard) {
            pictures = [.png(data)]
        } else {
            NSSound.beep()
            return
        }
        savePastedImages(pictures, markdownURL: markdownURL, asksForFolder: true, insert: insert)
    }

    /// What a paste of a picture gives: pixels, or an image file.
    private enum PastedPicture {
        case png(Data)
        case file(URL)
    }

    private func savePastedImages(_ pictures: [PastedPicture], markdownURL: URL, asksForFolder: Bool,
                                  insert: @escaping ([String]) -> Bool) {
        // The folder question can end later: the document can have
        // another place by then (a move in Finder), and the pictures and
        // their addresses would be for the old one.
        guard currentFileURL?.standardizedFileURL == markdownURL.standardizedFileURL else {
            NSSound.beep()
            return
        }
        // A file that is in the pictures folder already is used as it
        // is: it is not a copy to take away.
        var copies: [URL] = []
        var images: [String] = []
        do {
            for picture in pictures {
                let imageURL: URL
                switch picture {
                case .png(let data):
                    imageURL = try MarkdownAssetResolution.savePastedImage(data, forMarkdownFile: markdownURL)
                    copies.append(imageURL)
                case .file(let file):
                    imageURL = try MarkdownAssetResolution.saveImageFile(copyOf: file, forMarkdownFile: markdownURL)
                    if imageURL != file { copies.append(imageURL) }
                }
                if let path = MarkdownAssetResolution.markdownPath(for: imageURL, from: markdownURL) {
                    // The name of a file that was in the folder already
                    // can have a character that ends the description (or
                    // the cell of a table), or a line break, which would
                    // end the paragraph.
                    let label = imageURL.deletingPathExtension().lastPathComponent
                        .components(separatedBy: .newlines).joined(separator: " ")
                        .replacing(/[\\\[\]|]/) { "\\" + $0.output }
                    images.append("![\(label)](\(path))")
                }
            }
        } catch {
            copies.forEach { try? FileManager.default.removeItem(at: $0) }
            guard asksForFolder, Self.sandboxRefused(error) else {
                presentImageError(error)
                return
            }
            // The reader gives the folder of the document, as for a paste
            // in the web editor.
            askForFolder(of: markdownURL, message: NSLocalizedString(
                "Choose the folder containing this Markdown file to save the pasted image.",
                comment: "Image paste permission message"
            )) { [weak self] in
                self?.savePastedImages(pictures, markdownURL: markdownURL, asksForFolder: false, insert: insert)
            }
            return
        }
        guard !images.isEmpty, insert(images) else {
            copies.forEach { try? FileManager.default.removeItem(at: $0) }
            return
        }
        hasUnsavedEditorChanges = true
        commitEdits(exitAfter: false)
    }

    /// The sandbox refused to read or write a file: the folder of the
    /// document, given by the reader, helps. It does not help a full
    /// disk or a file that cannot be read, which are errors to show.
    private static func sandboxRefused(_ error: any Error) -> Bool {
        (error as? CocoaError).map {
            [.fileWriteNoPermission, .fileReadNoPermission].contains($0.code)
        } ?? false
    }

    private func pngData(from pasteboard: NSPasteboard) -> Data? {
        if let data = pasteboard.data(forType: .png) {
            return data
        }
        if let tiff = pasteboard.data(forType: .tiff),
           let bitmap = NSBitmapImageRep(data: tiff),
           let png = bitmap.representation(using: .png, properties: [:]) {
            return png
        }
        if let image = NSImage(pasteboard: pasteboard),
           let tiff = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiff) {
            return bitmap.representation(using: .png, properties: [:])
        }
        return nil
    }

    private func presentImageError(_ error: any Error) {
        NSAlert(error: error).beginSheetModal(for: documentWindow)
    }

    func renameImage(at imageURL: URL) {
        guard !isEditorCommitInFlight else {
            commitEdits(exitAfter: false) { [weak self] success in
                guard success else { return }
                self?.renameImage(at: imageURL)
            }
            return
        }
        guard let markdownURL = currentFileURL else { return }
        let picturesDirectory = MarkdownAssetResolution.picturesDirectory(
            forMarkdownFile: markdownURL
        ).standardizedFileURL
        guard imageURL.standardizedFileURL.deletingLastPathComponent() == picturesDirectory,
              FileManager.default.fileExists(atPath: imageURL.path) else { return }

        let presentRename: (String) -> Void = { [weak self] markdown in
            guard let self else { return }
            let alert = NSAlert()
            alert.messageText = NSLocalizedString("Rename Image", comment: "Image rename alert title")
            alert.informativeText = NSLocalizedString(
                "Choose a new name for this image.",
                comment: "Image rename alert message"
            )
            let field = NSTextField(string: imageURL.deletingPathExtension().lastPathComponent)
            field.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
            alert.accessoryView = field
            alert.addButton(withTitle: NSLocalizedString("Rename", comment: "Image rename button"))
            alert.addButton(withTitle: NSLocalizedString("Cancel", comment: "Alert button"))
            alert.window.initialFirstResponder = field
            alert.beginSheetModal(for: self.documentWindow) { [weak self] response in
                guard let self, response == .alertFirstButtonReturn else { return }
                self.applyImageRename(
                    imageURL,
                    newName: field.stringValue,
                    markdownURL: markdownURL,
                    markdown: markdown
                )
            }
        }

        if let editor = mainSplit?.editorViewController {
            editor.fetchMarkdown { markdown in
                guard let markdown else { return }
                presentRename(markdown)
            }
        } else if let markdown = currentMarkdown {
            presentRename(markdown)
        }
    }

    private func applyImageRename(_ imageURL: URL,
                                  newName: String,
                                  markdownURL: URL,
                                  markdown: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("/"),
              !trimmed.contains("\\") else {
            NSSound.beep()
            return
        }
        let extensionName = imageURL.pathExtension
        let enteredExtension = URL(fileURLWithPath: trimmed).pathExtension
        guard enteredExtension.isEmpty
                || enteredExtension.caseInsensitiveCompare(extensionName) == .orderedSame else {
            NSSound.beep()
            return
        }
        let fileName = enteredExtension.isEmpty
            ? "\(trimmed).\(extensionName)"
            : trimmed
        let imageDirectory = imageURL.deletingLastPathComponent().standardizedFileURL
        let destination = imageDirectory
            .appendingPathComponent(fileName, isDirectory: false)
        guard destination.standardizedFileURL != imageURL.standardizedFileURL,
              destination.standardizedFileURL.deletingLastPathComponent() == imageDirectory,
              !FileManager.default.fileExists(atPath: destination.path),
              let oldPath = MarkdownAssetResolution.markdownPath(
                for: imageURL,
                from: markdownURL
              ),
              let newPath = MarkdownAssetResolution.markdownPath(
                for: destination,
                from: markdownURL
              ),
              let updated = MarkdownAssetResolution.replacingImagePath(
                in: markdown,
                from: oldPath,
                to: newPath
              ),
              updated != markdown else {
            NSSound.beep()
            return
        }

        do {
            try FileManager.default.moveItem(at: imageURL, to: destination)
        } catch {
            presentImageError(error)
            return
        }

        let diskState = diskFileState(
            for: currentFileURL,
            expectedMarkdown: editorBaselineMarkdown ?? currentMarkdown
        )
        saveEditedMarkdown(updated, diskState: diskState) { [weak self] result in
            guard let self else { return }
            switch result {
            case .saved:
                self.currentMarkdown = updated
                self.markdownDocument?.replaceContents(markdown: updated, fileURL: markdownURL)
                if let editor = self.mainSplit?.editorViewController {
                    editor.replaceMarkdown(updated)
                    self.editorDraftMarkdown = nil
                    self.editorBaselineMarkdown = updated
                    self.editorChangeRevision = 0
                    self.hasUnsavedEditorChanges = false
                }
                self.renderCurrentDocument(text: updated, fileURL: markdownURL)
            case let .reloaded(externalMarkdown):
                self.restoreRenamedImage(from: destination, to: imageURL)
                self.adoptExternalMarkdown(
                    externalMarkdown,
                    editor: self.mainSplit?.editorViewController,
                    exitAfter: false
                )
            case .cancelled:
                self.restoreRenamedImage(from: destination, to: imageURL)
                self.rerenderCurrentPreview()
            }
        }
    }

    private func restoreRenamedImage(from destination: URL, to original: URL) {
        do {
            try FileManager.default.moveItem(at: destination, to: original)
        } catch {
            presentImageError(error)
        }
    }
}
