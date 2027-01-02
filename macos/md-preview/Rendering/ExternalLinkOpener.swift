import AppKit

@MainActor
enum ExternalLinkOpener {
    static func openLocalFile(_ file: URL) {
        let workspace = NSWorkspace.shared
        guard let application = workspace.urlForApplication(toOpen: file) else {
            if FileManager.default.fileExists(atPath: file.path) {
                workspace.activateFileViewerSelecting([file])
            }
            return
        }
        let bundleID = Bundle(url: application)?.bundleIdentifier
        let appName = application.deletingPathExtension().lastPathComponent
        if ExternalLinkPolicy.isExecutionHandler(bundleIdentifier: bundleID, appName: appName) {
            if FileManager.default.fileExists(atPath: file.path) {
                workspace.activateFileViewerSelecting([file])
            }
            return
        }
        workspace.open(file)
    }

    /// Called only for an explicit link activation or the Open Link menu action.
    static func open(_ url: URL, window: NSWindow?) {
        let defaults = AppearanceMode.sharedDefaults()
        let decision = ExternalLinkPolicy.decision(for: url, defaults: defaults)
        guard decision != .blocked else { return }
        if decision == .open {
            NSWorkspace.shared.open(url)
            return
        }
        guard window?.attachedSheet == nil else { return }
        let alert = NSAlert()
        guard let application = NSWorkspace.shared.urlForApplication(toOpen: url) else {
            alert.messageText = NSLocalizedString("No application can open this link", comment: "External link")
            alert.informativeText = url.absoluteString
            alert.addButton(withTitle: NSLocalizedString("OK", comment: "External link"))
            if let window { alert.beginSheetModal(for: window) }
            else { alert.runModal() }
            return
        }
        let appName = FileManager.default.displayName(atPath: application.path)
        alert.messageText = String(format: NSLocalizedString("Allow this document to open “%@”?", comment: "External link"), appName)
        alert.addButton(withTitle: NSLocalizedString("Cancel", comment: "External link"))
        alert.addButton(withTitle: NSLocalizedString("Allow", comment: "External link"))
        let alwaysAllow = alert.addButton(withTitle: NSLocalizedString("Always Allow", comment: "External link"))
        alwaysAllow.toolTip = String(format: NSLocalizedString("Allow all %@: links in documents and Quick Look.", comment: "External link"), url.scheme!.lowercased())
        alert.buttons[0].keyEquivalent = "\r"
        alert.buttons[1].keyEquivalent = ""
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .alertSecondButtonReturn || response == .alertThirdButtonReturn else { return }
            if response == .alertThirdButtonReturn {
                ExternalLinkPolicy.remember(url, defaults: defaults)
            }
            NSWorkspace.shared.open(url)
        }
        if let window { alert.beginSheetModal(for: window, completionHandler: finish) }
        else { finish(alert.runModal()) }
    }
}
