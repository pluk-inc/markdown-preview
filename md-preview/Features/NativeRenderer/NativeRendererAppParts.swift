//
//  NativeRendererAppParts.swift
//  md-preview
//

import AppKit

/// What the native page asks of the app around it: the items of the menu
/// bar that its context menu shows again, the windows of one table
/// and of one diagram, and the setting of the editor for the Markdown
/// source. The delegate of the app gives them. A host with no
/// menu bar and no windows of its own (the Quick Look extension) has
/// none: the context menu is then without those items, a table and a
/// diagram do not open in a window, and the page never shows the source.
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
    /// Opens a table of `page` alone in a window (Expand Table). `sourceFrame`
    /// gives where the table is on the screen at the time of the call, or
    /// `nil` when none of it shows: the window grows from there, and
    /// goes back to it.
    func presentTable(markdown: String, title: String?, of page: NativeRendererView, sourceFrame: @escaping () -> NSRect?)
    /// The editor shows the Markdown source, not the page (View > Show
    /// Markdown Source).
    var editorShowsSource: Bool { get }
    /// Opens a diagram of `page` alone in a window, from its SVG. `source`
    /// is the text of the diagram, for Share and Copy there. `sourceFrame`
    /// is for the diagram what the one of `presentTable` is for the table.
    func presentDiagram(svg: String, source: String, title: String?, of page: NativeRendererView, sourceFrame: @escaping () -> NSRect?)
}
