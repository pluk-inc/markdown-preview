// Prints the accessibility tree of the native page of a running app, as
// an accessibility client (VoiceOver) reads it: one element on each line,
// indented by its depth, with its role, its role description, its label
// or title, its value, and its actions. A developer tool: it is not part
// of the app.
//
//   swift markdown-core/tests/axdump.swift <pid> [--frames] [--limit N] [--window title]
//
// --frames adds each element's frame (points of the screen, rounded);
// --limit stops after N elements (all by default); --window takes the
// first window whose title has that text (the front one by default). The terminal that runs
// it needs the Accessibility permission (System Settings, Privacy &
// Security). Compare the output with an earlier one to see what changed.

import AppKit
import ApplicationServices

var arguments = Array(CommandLine.arguments.dropFirst())
let frames = arguments.contains("--frames")
var limit = Int.max
if let at = arguments.firstIndex(of: "--limit"), at + 1 < arguments.count, let n = Int(arguments[at + 1]) {
    limit = n
    arguments.removeSubrange(at...at + 1)
}
var windowTitle: String?
if let at = arguments.firstIndex(of: "--window"), at + 1 < arguments.count {
    windowTitle = arguments[at + 1]
    arguments.removeSubrange(at...at + 1)
}
guard let first = arguments.first(where: { !$0.hasPrefix("--") }), let pid = pid_t(first) else {
    FileHandle.standardError.write("usage: axdump <pid> [--frames] [--limit N] [--window title]\n".data(using: .utf8)!)
    exit(2)
}
guard AXIsProcessTrusted() else {
    FileHandle.standardError.write("axdump: this terminal needs the Accessibility permission\n".data(using: .utf8)!)
    exit(1)
}

func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
    var value: AnyObject?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

func actions(_ element: AXUIElement) -> [String] {
    var names: CFArray?
    AXUIElementCopyActionNames(element, &names)
    // The actions that each element has say nothing.
    return ((names as? [String]) ?? []).filter { !["AXShowMenu", "AXScrollToVisible"].contains($0) }
}

func children(_ element: AXUIElement) -> [AXUIElement] {
    (attribute(element, "AXChildren") as? [AXUIElement]) ?? []
}

/// The page: the element that has the page's rotors, under a window.
func findPage(_ element: AXUIElement, depth: Int = 0) -> AXUIElement? {
    if attribute(element, "AXCustomRotors") != nil, (attribute(element, "AXRole") as? String) == "AXGroup" {
        return element
    }
    guard depth < 12 else { return nil }
    for child in children(element) {
        if let page = findPage(child, depth: depth + 1) { return page }
    }
    return nil
}

func short(_ value: AnyObject?) -> String? {
    guard let value else { return nil }
    var text: String
    if let string = value as? String {
        text = string
    } else if let number = value as? NSNumber {
        text = number.stringValue
    } else {
        return nil
    }
    text = text.replacingOccurrences(of: "\n", with: "⏎")
    if text.count > 70 { text = String(text.prefix(67)) + "…" }
    return text.isEmpty ? nil : "\"\(text)\""
}

func frame(_ element: AXUIElement) -> String? {
    guard frames, let position = attribute(element, "AXPosition"), let size = attribute(element, "AXSize") else { return nil }
    var point = CGPoint.zero, extent = CGSize.zero
    AXValueGetValue(position as! AXValue, .cgPoint, &point)
    AXValueGetValue(size as! AXValue, .cgSize, &extent)
    return "[\(Int(point.x.rounded())),\(Int(point.y.rounded())) \(Int(extent.width.rounded()))x\(Int(extent.height.rounded()))]"
}

var printed = 0
func dump(_ element: AXUIElement, depth: Int) {
    guard printed < limit else { return }
    printed += 1
    var line = String(repeating: "  ", count: depth)
    line += (attribute(element, "AXRole") as? String) ?? "?"
    if let description = attribute(element, "AXRoleDescription") as? String { line += " (\(description))" }
    for name in ["AXTitle", "AXDescription"] {
        if let text = short(attribute(element, name)) { line += " \(text)" }
    }
    if let value = short(attribute(element, "AXValue")) { line += " = \(value)" }
    if (attribute(element, "AXExpanded") as? Bool) == false { line += " closed" }
    if (attribute(element, "AXEnabled") as? Bool) == false { line += " disabled" }
    let names = actions(element)
    if !names.isEmpty { line += " {\(names.joined(separator: ","))}" }
    if let frame = frame(element) { line += " \(frame)" }
    print(line)
    for child in children(element) { dump(child, depth: depth + 1) }
}

let app = AXUIElementCreateApplication(pid)
// A window on another Space is not in AXWindows; the main window is.
let listed = (attribute(app, "AXWindows") as? [AXUIElement]) ?? []
let main = attribute(app, "AXMainWindow").map { [$0 as! AXUIElement] } ?? []
let windows = (listed + main.filter { window in !listed.contains { CFEqual($0, window) } }).filter { window in
    windowTitle.map { ((attribute(window, "AXTitle") as? String) ?? "").contains($0) } ?? true
}
guard let page = windows.lazy.compactMap({ findPage($0) }).first else {
    FileHandle.standardError.write("axdump: no native page in the windows of \(pid)\n".data(using: .utf8)!)
    exit(1)
}
if let rotors = attribute(page, "AXCustomRotors") as? [AnyObject] { print("rotors: \(rotors.count)") }
dump(page, depth: 0)
