//
//  NativeRendererAppParts.swift
//  md-preview
//

import AppKit

/// What the native page asks of the app around it: the items of the menu
/// bar that its context menu shows again, and the windows of one table
/// and of one diagram. The delegate of the app gives them. A host with no
/// menu bar and no windows of its own (the Quick Look extension) has
/// none: the context menu is then without those items, and a table and a
/// diagram do not open in a window.
@MainActor
protocol NativeRendererAppParts {
    /// The item of the menu bar with this command (Edit > Copy).
    func makeContextMenuItem(action: Selector) -> NSMenuItem?
    /// The submenu of the menu bar that has this command (Edit > Speech).
    func makeContextMenuItem(containing action: Selector) -> NSMenuItem?
    /// The Format menu, as a submenu.
    func makeFormatContextMenuItem() -> NSMenuItem?
    /// The named Format commands, each as its own item.
    func makeFormatContextMenuItems(commands: [String]) -> [NSMenuItem]
    /// Opens a table of `page` alone in a window (Expand Table).
    func presentTable(markdown: String, title: String?, of page: NativeRendererView)
    /// Opens a diagram of `page` alone in a window, from its SVG.
    func presentDiagram(svg: String, title: String?, of page: NativeRendererView)
}
