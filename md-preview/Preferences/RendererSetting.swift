//
//  RendererSetting.swift
//  md-preview
//

import Foundation

/// Which renderer draws a document in Read mode. The web view is the
/// default and has every feature. The native renderer is experimental: it
/// is faster to open, and it gets the web view's features one at a time.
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
            chosenThisLaunch
                ?? UserDefaults.standard.string(forKey: defaultsKey).flatMap(RendererSetting.init(rawValue:))
                ?? .web
        }
        set {
            chosenThisLaunch = newValue
            if newValue == .web {
                UserDefaults.standard.removeObject(forKey: defaultsKey)
            } else {
                UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey)
            }
        }
    }
}
