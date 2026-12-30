import Foundation

/// The titles of alerts and callouts that have none of their own, by kind.
nonisolated enum CalloutTitles {
    static let all: [String: String] = [
        "note": NSLocalizedString("Note", comment: "Default Markdown callout title"),
        "tip": NSLocalizedString("Tip", comment: "Default Markdown callout title"),
        "important": NSLocalizedString("Important", comment: "Default Markdown callout title"),
        "warning": NSLocalizedString("Warning", comment: "Default Markdown callout title"),
        "caution": NSLocalizedString("Caution", comment: "Default Markdown callout title"),
        "abstract": NSLocalizedString("Abstract", comment: "Default Markdown callout title"),
        "info": NSLocalizedString("Info", comment: "Default Markdown callout title"),
        "todo": NSLocalizedString("Todo", comment: "Default Markdown callout title"),
        "success": NSLocalizedString("Success", comment: "Default Markdown callout title"),
        "question": NSLocalizedString("Question", comment: "Default Markdown callout title"),
        "failure": NSLocalizedString("Failure", comment: "Default Markdown callout title"),
        "danger": NSLocalizedString("Danger", comment: "Default Markdown callout title"),
        "bug": NSLocalizedString("Bug", comment: "Default Markdown callout title"),
        "example": NSLocalizedString("Example", comment: "Default Markdown callout title"),
        "quote": NSLocalizedString("Quote", comment: "Default Markdown callout title"),
        "summary": NSLocalizedString("Summary", comment: "Default Markdown callout title"),
        "tldr": NSLocalizedString("Tldr", comment: "Default Markdown callout title"),
        "hint": NSLocalizedString("Hint", comment: "Default Markdown callout title"),
        "check": NSLocalizedString("Check", comment: "Default Markdown callout title"),
        "done": NSLocalizedString("Done", comment: "Default Markdown callout title"),
        "help": NSLocalizedString("Help", comment: "Default Markdown callout title"),
        "faq": NSLocalizedString("Faq", comment: "Default Markdown callout title"),
        "attention": NSLocalizedString("Attention", comment: "Default Markdown callout title"),
        "fail": NSLocalizedString("Fail", comment: "Default Markdown callout title"),
        "missing": NSLocalizedString("Missing", comment: "Default Markdown callout title"),
        "error": NSLocalizedString("Error", comment: "Default Markdown callout title"),
        "cite": NSLocalizedString("Cite", comment: "Default Markdown callout title")
    ]
}
