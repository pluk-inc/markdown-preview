//
//  RendererSetting.swift
//  md-preview
//

import Foundation
import Metal

/// Which renderer draws a document in Read mode, and a Quick Look preview.
/// Every install starts with the native renderer (`startNativeOnce`); the
/// reader can go back to the web view in Settings.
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
            store.set(newValue.rawValue, forKey: defaultsKey)
        }
    }

    /// The value of the launch argument; it does not change in a process.
    private static let launchArgument = UserDefaults.standard
        .volatileDomain(forName: UserDefaults.argumentDomain)[defaultsKey] as? String

    /// The settings that the app shares with its Quick Look extension,
    /// which draws a preview with the renderer of the app.
    private static var store: UserDefaults { AppearanceMode.sharedDefaults() ?? .standard }

    private static let didStartNativeKey = "MarkdownPreview.didStartNativeRenderer"

    static func startNativeOnce() {
        guard !store.bool(forKey: didStartNativeKey), MTLCreateSystemDefaultDevice() != nil else { return }
        store.set(native.rawValue, forKey: defaultsKey)
        store.set(true, forKey: didStartNativeKey)
    }
}
