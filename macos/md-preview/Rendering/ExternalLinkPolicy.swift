import Foundation

/// Shared by the renderer, document windows, and Quick Look.
nonisolated enum ExternalLinkPolicy {
    static let blockedSchemes = ["javascript", "vbscript", "data", "file", "about", "blob", "filesystem", "md-asset"]
    static let defaultsKey = "MarkdownPreview.approvedLinkSchemes"
    static let generationKey = defaultsKey + ".generation"

    static func isFileHandlerApproved(
        bundleIdentifier: String,
        fileExtension: String,
        defaults: UserDefaults?
    ) -> Bool {
        guard !bundleIdentifier.isEmpty, !fileExtension.isEmpty else { return false }
        let key = approvalKey(for: "file.\(bundleIdentifier).\(fileExtension)", defaults: defaults)
        return defaults?.bool(forKey: key) ?? false
    }

    static func rememberFileHandler(
        bundleIdentifier: String,
        fileExtension: String,
        defaults: UserDefaults?
    ) {
        guard !bundleIdentifier.isEmpty, !fileExtension.isEmpty else { return }
        let key = approvalKey(for: "file.\(bundleIdentifier).\(fileExtension)", defaults: defaults)
        defaults?.set(true, forKey: key)
    }

    enum Decision: Equatable { case blocked, open, confirm }

    static func isExternal(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), !scheme.isEmpty else { return false }
        return !blockedSchemes.contains(scheme)
    }

    static func decision(for url: URL, defaults: UserDefaults?) -> Decision {
        guard isExternal(url), let scheme = url.scheme?.lowercased() else { return .blocked }
        if ["http", "https", "mailto", "md-preview"].contains(scheme)
            || (defaults?.bool(forKey: approvalKey(for: scheme, defaults: defaults)) ?? false) {
            return .open
        }
        return .confirm
    }

    static func remember(_ url: URL, defaults: UserDefaults?) {
        guard isExternal(url), let scheme = url.scheme?.lowercased() else { return }
        defaults?.set(true, forKey: approvalKey(for: scheme, defaults: defaults))
    }

    /// Separate keys avoid read-modify-write races between the app and Quick Look.
    /// Reset rotates the namespace: a writer holding an old key cannot restore it.
    static func approvalKey(for scheme: String, defaults: UserDefaults?) -> String {
        let generation = defaults?.string(forKey: generationKey) ?? "initial"
        return defaultsKey + "." + generation + "." + scheme.lowercased()
    }

    static func reset(defaults: UserDefaults?) {
        defaults?.set(UUID().uuidString, forKey: generationKey)
    }
}
