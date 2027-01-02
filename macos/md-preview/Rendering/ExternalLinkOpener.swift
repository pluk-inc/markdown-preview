import AppKit

@MainActor
enum ExternalLinkOpener {
    static func openLocalFile(_ file: URL, window: NSWindow?) {
        let target = file.resolvingSymlinksInPath().standardizedFileURL
        guard let application = NSWorkspace.shared.urlForApplication(toOpen: target) else {
            guard window?.attachedSheet == nil else { return }
            let alert = NSAlert()
            alert.messageText = NSLocalizedString("No application can open this link", comment: "External link")
            alert.informativeText = target.path
            alert.addButton(withTitle: NSLocalizedString("OK", comment: "External link"))
            if let window { alert.beginSheetModal(for: window) }
            else { alert.runModal() }
            return
        }
        let defaults = AppearanceMode.sharedDefaults()
        let bundleID = Bundle(url: application)?.bundleIdentifier ?? ""
        let ext = target.pathExtension.lowercased()
        let isDir = (try? target.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        let canRemember = !bundleID.isEmpty && !ext.isEmpty && !isDir
        if canRemember,
           ExternalLinkPolicy.isFileHandlerApproved(bundleIdentifier: bundleID, fileExtension: ext, defaults: defaults) {
            NSWorkspace.shared.open(target)
            return
        }
        guard window?.attachedSheet == nil else { return }
        let alert = NSAlert()
        let appName = FileManager.default.displayName(atPath: application.path)
        alert.messageText = String(
            format: NSLocalizedString("Allow %@ to open “%@”?", comment: "External link"),
            appName,
            target.lastPathComponent
        )
        alert.informativeText = target.path
        alert.addButton(withTitle: NSLocalizedString("Cancel", comment: "External link"))
        alert.addButton(withTitle: NSLocalizedString("Allow", comment: "External link"))
        if canRemember {
            let alwaysAllow = alert.addButton(withTitle: NSLocalizedString("Always Allow", comment: "External link"))
            alwaysAllow.toolTip = String(
                format: NSLocalizedString("Allow %@ to open all .%@ files.", comment: "External link"),
                appName,
                ext
            )
        }
        alert.buttons[0].keyEquivalent = "\r"
        alert.buttons[1].keyEquivalent = ""
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .alertSecondButtonReturn || (canRemember && response == .alertThirdButtonReturn) else { return }
            if canRemember, response == .alertThirdButtonReturn {
                ExternalLinkPolicy.rememberFileHandler(bundleIdentifier: bundleID, fileExtension: ext, defaults: defaults)
            }
            NSWorkspace.shared.open(target)
        }
        if let window { alert.beginSheetModal(for: window, completionHandler: finish) }
        else { finish(alert.runModal()) }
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
