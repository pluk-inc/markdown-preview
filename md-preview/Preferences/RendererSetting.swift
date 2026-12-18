//
//  RendererSetting.swift
//  md-preview
//

import Foundation
import Metal

/// Which renderer draws a document in Read mode, and a Quick Look preview.
/// The native renderer is faster to open; the web view has every feature.
/// The first renderer of an install depends on whether it used the app
/// before (`chooseForNewInstall`); the reader can switch in Settings.
enum RendererSetting: String {
    case web
    case native

    static let defaultsKey = "MarkdownPreview.renderer"

    /// The renderer chosen in Settings during this launch. A launch
    /// argument (`-MarkdownPreview.renderer native`) wins over the stored
    /// value, so without this a change in Settings is stored but the app
    /// keeps the renderer of the argument, and the toggle turns back.
    /// Read and written on the main thread only.
    nonisolated(unsafe) private static var chosenThisLaunch: RendererSetting?

    static var current: RendererSetting {
        get {
            (chosenThisLaunch?.rawValue
                ?? launchArgument
                ?? store.string(forKey: defaultsKey))
                .flatMap(RendererSetting.init(rawValue:)) ?? .web
        }
        set {
            chosenThisLaunch = newValue
            // The web view is stored too, not as no value: with no value,
            // a build that did not move its old value yet would bring
            // "native" back at its next launch (`moveToSharedSettings`).
            store.set(newValue.rawValue, forKey: defaultsKey)
        }
    }

    /// The value of the launch argument; it does not change in a process.
    private static let launchArgument = UserDefaults.standard
        .volatileDomain(forName: UserDefaults.argumentDomain)[defaultsKey] as? String

    /// The settings that the app shares with its Quick Look extension,
    /// which draws a preview with the renderer of the app.
    private static var store: UserDefaults { AppearanceMode.sharedDefaults() ?? .standard }

    /// Stores the first renderer of an install that has no choice yet:
    /// native for a new install, the web view for one that used the app
    /// before or for a Mac with no Metal device, where the native page
    /// cannot draw. Stored, not read from the fallback of `current`, so the
    /// Quick Look extension draws with the same renderer, and so a later
    /// change of the fallback does not move a reader. Call at launch after
    /// `moveToSharedSettings()`, before the first read of `current`.
    static func chooseForNewInstall(hasUsedAppBefore: Bool) {
        // The stored value only: a launch argument is in `store` too, and
        // is for this launch alone.
        let domain = AppearanceMode.sharedSuiteName ?? Bundle.main.bundleIdentifier ?? ""
        guard store.persistentDomain(forName: domain)?[defaultsKey] == nil else { return }
        let startsNative = !hasUsedAppBefore && MTLCreateSystemDefaultDevice() != nil
        store.set((startsNative ? native : web).rawValue, forKey: defaultsKey)
    }

    /// Up to 0.0.77 the choice was in the app's own settings, which the
    /// extension cannot read: the app moves it at its launch.
    static func moveToSharedSettings() {
        // The usual launch has nothing to move: one read of the key says so.
        guard UserDefaults.standard.object(forKey: defaultsKey) != nil,
              let shared = AppearanceMode.sharedDefaults(),
              let own = Bundle.main.bundleIdentifier.flatMap(UserDefaults.standard.persistentDomain(forName:)),
              let chosen = own[defaultsKey] as? String else { return }
        // The old value goes also when the shared settings have a choice
        // (another build of the app moved its own, or the reader chose
        // in that build since): the newer choice stays.
        if shared.string(forKey: defaultsKey) == nil { shared.set(chosen, forKey: defaultsKey) }
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }
}
