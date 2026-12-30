import Foundation
import MDCore

/// The words that the core shows on the page, in the language of the app.
nonisolated enum CoreWords {
    static func give(to ctx: UnsafeMutableRawPointer?) {
        giveFigureMessages(to: ctx)
        giveAlertTitles(to: ctx)
    }

    private static func giveAlertTitles(to ctx: UnsafeMutableRawPointer?) {
        let alertTitles = CalloutTitles.all
        let titleStorage = alertTitles.flatMap { [strdup($0.key), strdup($0.value)] }
        let pairs = titleStorage.map { $0.map { UnsafePointer<CChar>($0) } }
        pairs.withUnsafeBufferPointer { mdcore_set_alert_titles(ctx, $0.baseAddress, alertTitles.count) }
        titleStorage.forEach { free($0) }
    }

    /// The words of the messages of a diagram that has an error, the
    /// ones of the web page (`MarkdownHTML.diagramMessagesJS`).
    private static func giveFigureMessages(to ctx: UnsafeMutableRawPointer?) {
        let words = [
            NSLocalizedString("The diagram could not be drawn.", comment: "Mermaid diagram error"),
            NSLocalizedString("This diagram type is not supported.", comment: "Mermaid diagram error"),
            NSLocalizedString("The diagram has a syntax error.", comment: "Mermaid diagram error"),
            NSLocalizedString("The diagram is not valid.", comment: "Mermaid diagram error"),
            NSLocalizedString("The diagram is too large to draw.", comment: "Mermaid diagram error"),
            NSLocalizedString("This diagram is empty.", comment: "Shown for a Mermaid code block with no source"),
            NSLocalizedString("Line %d, column %d", comment: "Position of a Mermaid diagram error: line, then column"),
            NSLocalizedString("Details", comment: "Title of a collapsible <details> section of raw HTML that has no <summary>"),
        ].map { strdup($0) }
        defer { words.forEach { free($0) } }
        var messages = mdcore_figure_messages(
            other: words[0], unsupported: words[1], syntax: words[2], semantic: words[3],
            limit: words[4], empty: words[5], position: words[6], details: words[7]
        )
        mdcore_set_figure_messages(ctx, &messages)
    }
}
