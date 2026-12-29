//
//  SecureWebAddress.swift
//  md-preview
//

import Foundation

/// The address to download a picture of the web from.
nonisolated enum SecureWebAddress {
    /// `https` as is, and an `http` address as `https`, since App
    /// Transport Security blocks plain `http` and most image hosts serve
    /// both. Nil for each other scheme.
    static func url(_ source: String) -> URL? {
        guard var components = URLComponents(string: source) else { return nil }
        switch components.scheme?.lowercased() {
        case "https": break
        case "http": components.scheme = "https"
        default: return nil
        }
        return components.url
    }
}
