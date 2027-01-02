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

    func testFileHandlerApprovalsAreScopedPerAppAndExtensionAndClearedOnReset() throws {
        let suite = "AppLinkFileHandlerTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertFalse(ExternalLinkPolicy.isFileHandlerApproved(
            bundleIdentifier: "com.microsoft.VSCode",
            fileExtension: "py",
            defaults: defaults
        ))
        ExternalLinkPolicy.rememberFileHandler(
            bundleIdentifier: "com.microsoft.VSCode",
            fileExtension: "PY",
            defaults: defaults
        )
        XCTAssertTrue(ExternalLinkPolicy.isFileHandlerApproved(
            bundleIdentifier: "com.microsoft.vscode",
            fileExtension: "py",
            defaults: defaults
        ))
        XCTAssertFalse(ExternalLinkPolicy.isFileHandlerApproved(
            bundleIdentifier: "org.python.PythonLauncher",
            fileExtension: "py",
            defaults: defaults
        ))
        XCTAssertFalse(ExternalLinkPolicy.isFileHandlerApproved(
            bundleIdentifier: "com.microsoft.VSCode",
            fileExtension: "sh",
            defaults: defaults
        ))

        ExternalLinkPolicy.rememberFileHandler(bundleIdentifier: "com.microsoft.VSCode", fileExtension: "", defaults: defaults)
        ExternalLinkPolicy.rememberFileHandler(bundleIdentifier: "", fileExtension: "py", defaults: defaults)
        XCTAssertFalse(ExternalLinkPolicy.isFileHandlerApproved(bundleIdentifier: "com.microsoft.VSCode", fileExtension: "", defaults: defaults))
        XCTAssertFalse(ExternalLinkPolicy.isFileHandlerApproved(bundleIdentifier: "", fileExtension: "py", defaults: defaults))

        ExternalLinkPolicy.reset(defaults: defaults)
        XCTAssertFalse(ExternalLinkPolicy.isFileHandlerApproved(
            bundleIdentifier: "com.microsoft.VSCode",
            fileExtension: "py",
            defaults: defaults
        ))
    }
}
