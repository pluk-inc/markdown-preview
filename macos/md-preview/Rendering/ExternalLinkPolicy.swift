import Foundation

/// Shared by the renderer, document windows, and Quick Look.
nonisolated enum ExternalLinkPolicy {
    static let blockedSchemes = ["javascript", "vbscript", "data", "file", "about", "blob", "filesystem", "md-asset"]
    static let defaultsKey = "MarkdownPreview.approvedLinkSchemes"
    static let generationKey = defaultsKey + ".generation"

    private static let executionHandlerBundleIDs: Set<String> = [
        "com.apple.automator",
        "com.apple.diskimagemounter",
        "com.apple.installer",
        "com.apple.jarlauncher",
        "com.apple.python.pythonlauncher",
        "com.apple.scripteditor2",
        "com.apple.shortcuts",
        "com.apple.terminal",
        "com.github.wez.wezterm",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "dev.warp.warp-stable",
        "net.kovidgoyal.kitty",
        "org.alacritty",
        "org.python.pythonlauncher",
    ]

    static func isExecutionHandler(bundleIdentifier: String?, appName: String) -> Bool {
        if let id = bundleIdentifier?.lowercased() {
            if executionHandlerBundleIDs.contains(id) || id.hasPrefix("org.python.pythonlauncher") {
                return true
            }
        }
        return appName.lowercased() == "python launcher"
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
