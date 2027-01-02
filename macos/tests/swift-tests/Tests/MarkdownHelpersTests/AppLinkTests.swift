import XCTest
@testable import MarkdownHelpers

final class AppLinkTests: XCTestCase {

    func testNativePolicyAndPersistedApprovals() throws {
        let suite = "AppLinkTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        for scheme in ["claude", "codex", "cursor", "vscode", "obsidian", "x-devonthink-item", "OBSIDIAN", "new-app+v2"] {
            let url = try XCTUnwrap(URL(string: "\(scheme)://test"))
            XCTAssertEqual(ExternalLinkPolicy.decision(for: url, defaults: defaults), .confirm)
        }
        let approved = try XCTUnwrap(URL(string: "CUSTOM://first"))
        ExternalLinkPolicy.remember(approved, defaults: defaults)
        let reopenedDefaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        XCTAssertEqual(ExternalLinkPolicy.decision(for: URL(string: "custom://another")!, defaults: reopenedDefaults), .open)
        XCTAssertEqual(ExternalLinkPolicy.decision(for: URL(string: "different://test")!, defaults: defaults), .confirm)
        ExternalLinkPolicy.reset(defaults: defaults)
        XCTAssertEqual(ExternalLinkPolicy.decision(for: approved, defaults: defaults), .confirm)
        for value in ["https://example.com", "http://example.com", "mailto:test@example.com", "md-preview://file/tmp/test.md", "MD-PREVIEW://file/tmp/test.md"] {
            XCTAssertEqual(ExternalLinkPolicy.decision(for: URL(string: value)!, defaults: defaults), .open)
        }
        // Persisted values can never override the unsafe-scheme boundary.
        for scheme in ExternalLinkPolicy.blockedSchemes {
            defaults.set(true, forKey: ExternalLinkPolicy.approvalKey(for: scheme, defaults: defaults))
        }
        for scheme in ExternalLinkPolicy.blockedSchemes {
            let url = try XCTUnwrap(URL(string: "\(scheme):test"))
            XCTAssertEqual(ExternalLinkPolicy.decision(for: url, defaults: defaults), .blocked)
        }
        XCTAssertEqual(ExternalLinkPolicy.decision(for: URL(string: "relative.md")!, defaults: nil), .blocked)
        XCTAssertEqual(ExternalLinkPolicy.decision(for: approved, defaults: nil), .confirm)
    }

    func testResetIgnoresAnApprovalWriteThatStartedBeforeReset() throws {
        let suite = "AppLinkRaceTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = URL(string: "old-app://test")!
        ExternalLinkPolicy.remember(old, defaults: defaults)
        let pendingKey = ExternalLinkPolicy.approvalKey(for: "pending-app", defaults: defaults)
        ExternalLinkPolicy.reset(defaults: defaults)
        defaults.set(true, forKey: pendingKey) // delayed extension write
        XCTAssertEqual(ExternalLinkPolicy.decision(for: old, defaults: defaults), .confirm)
        XCTAssertEqual(ExternalLinkPolicy.decision(for: URL(string: "pending-app://test")!, defaults: defaults), .confirm)
        let fresh = URL(string: "fresh-app://test")!
        ExternalLinkPolicy.remember(fresh, defaults: defaults)
        XCTAssertEqual(ExternalLinkPolicy.decision(for: fresh, defaults: defaults), .open)
    }

    func testExecutionHandlersAreDetected() {
        for (bundleID, appName) in [
            ("org.python.PythonLauncher", "Python Launcher"),
            ("org.python.PythonLauncher.3.12", "Python Launcher"),
            (nil as String?, "Python Launcher"),
            ("com.apple.Terminal", "Terminal"),
            ("com.googlecode.iterm2", "iTerm"),
            ("com.apple.Automator", "Automator"),
            ("com.apple.ScriptEditor2", "Script Editor"),
            ("com.apple.JarLauncher", "Jar Launcher"),
        ] {
            XCTAssertTrue(
                ExternalLinkPolicy.isExecutionHandler(bundleIdentifier: bundleID, appName: appName),
                "Expected \(bundleID ?? appName) to be detected as an execution handler"
            )
        }
        for (bundleID, appName) in [
            ("com.microsoft.VSCode", "Visual Studio Code"),
            ("com.apple.dt.Xcode", "Xcode"),
            ("com.apple.TextEdit", "TextEdit"),
            ("com.apple.Preview", "Preview"),
            ("com.apple.finder", "Finder"),
        ] {
            XCTAssertFalse(
                ExternalLinkPolicy.isExecutionHandler(bundleIdentifier: bundleID, appName: appName),
                "Expected \(bundleID) not to be flagged as an execution handler"
            )
        }
    }
}
