import Foundation

/// Fence names supported by the bundled editor grammars, plus unhighlighted text.
nonisolated struct CodeLanguageOption: Identifiable, Equatable {
    let id: String
    let name: String
    /// A letter or two for the language, where no symbol of the system
    /// is its picture ("C", "JS").
    let glyph: String
    let aliases: String
    /// The symbol of the system that is its picture; nil: `glyph`.
    var symbol: String? = nil

    var displayName: String {
        id == CodeLanguageCatalog.plainTextID
            ? NSLocalizedString("Plain Text", comment: "Code language picker option for unhighlighted text")
            : name
    }
}

nonisolated enum CodeLanguageCatalog {
    static let all: [CodeLanguageOption] = [
        .init(id: "bash", name: "Bash", glyph: "$", aliases: "shell sh zsh console", symbol: "terminal"),
        .init(id: "c", name: "C", glyph: "C", aliases: "h"),
        .init(id: "cpp", name: "C++", glyph: "C⁺", aliases: "cc hpp"),
        .init(id: "csharp", name: "C#", glyph: "C#", aliases: "cs"),
        .init(id: "css", name: "CSS", glyph: "#", aliases: "scss", symbol: "curlybraces"),
        .init(id: "go", name: "Go", glyph: "Go", aliases: "golang", symbol: "doc.text"),
        .init(id: "hcl", name: "HCL", glyph: "{}", aliases: "terraform tf", symbol: "doc.text"),
        .init(id: "html", name: "HTML", glyph: "<>", aliases: "htm xml", symbol: "chevron.left.forwardslash.chevron.right"),
        .init(id: "java", name: "Java", glyph: "J", aliases: "", symbol: "cup.and.saucer"),
        .init(id: "javascript", name: "JavaScript", glyph: "JS", aliases: "js jsx node"),
        .init(id: "json", name: "JSON", glyph: "{}", aliases: "jsonc", symbol: "ellipsis.curlybraces"),
        .init(id: "kotlin", name: "Kotlin", glyph: "K", aliases: "kt", symbol: "doc.text"),
        .init(id: "objective-c", name: "Objective-C", glyph: "m", aliases: "objc objectivec"),
        .init(id: "text", name: "Plain Text", glyph: "¶", aliases: "txt plaintext", symbol: "doc"),
        .init(id: "python", name: "Python", glyph: "Py", aliases: "py", symbol: "doc.text"),
        .init(id: "ruby", name: "Ruby", glyph: "Rb", aliases: "rb", symbol: "diamond"),
        .init(id: "rust", name: "Rust", glyph: "Rs", aliases: "rs", symbol: "doc.text"),
        .init(id: "scala", name: "Scala", glyph: "Sc", aliases: "", symbol: "doc.text"),
        .init(id: "sql", name: "SQL", glyph: "SQL", aliases: "", symbol: "cylinder.split.1x2"),
        .init(id: "swift", name: "Swift", glyph: "", aliases: "", symbol: "swift"),
        .init(id: "toml", name: "TOML", glyph: "T", aliases: "", symbol: "doc.text"),
        .init(id: "typescript", name: "TypeScript", glyph: "TS", aliases: "ts tsx"),
        .init(id: "yaml", name: "YAML", glyph: "Y", aliases: "yml", symbol: "doc.text"),
    ].sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

    /// More languages whose code the native page colors. A list for
    /// that page has those of them that its core offers (`list(with:)`).
    static let nativeOnly: [CodeLanguageOption] = [
        .init(id: "diff", name: "Diff", glyph: "±", aliases: "patch", symbol: "plus.forwardslash.minus"),
        .init(id: "graphql", name: "GraphQL", glyph: "GQ", aliases: "gql", symbol: "doc.text"),
        .init(id: "ini", name: "INI", glyph: "[]", aliases: "", symbol: "doc.text"),
        .init(id: "less", name: "Less", glyph: "{}", aliases: "", symbol: "curlybraces"),
        .init(id: "lua", name: "Lua", glyph: "Lu", aliases: "", symbol: "doc.text"),
        .init(id: "makefile", name: "Makefile", glyph: "Mk", aliases: "make mk", symbol: "hammer"),
        .init(id: "markdown", name: "Markdown", glyph: "M↓", aliases: "md", symbol: "book"),
        .init(id: "perl", name: "Perl", glyph: "Pl", aliases: "pl", symbol: "doc.text"),
        .init(id: "php", name: "PHP", glyph: "<?", aliases: "", symbol: "doc.text"),
        .init(id: "php-template", name: "PHP Template", glyph: "<?", aliases: "", symbol: "doc.text"),
        .init(id: "python-repl", name: "Python REPL", glyph: ">>", aliases: "pycon", symbol: "terminal"),
        .init(id: "r", name: "R", glyph: "R", aliases: "", symbol: "doc.text"),
        .init(id: "scss", name: "SCSS", glyph: "#", aliases: "", symbol: "curlybraces"),
        .init(id: "shellsession", name: "Shell Session", glyph: "$", aliases: "", symbol: "terminal"),
        .init(id: "vbnet", name: "Visual Basic", glyph: "VB", aliases: "vb", symbol: "doc.text"),
        .init(id: "wasm", name: "WebAssembly", glyph: "WA", aliases: "", symbol: "doc.text"),
        .init(id: "xml", name: "XML", glyph: "<>", aliases: "", symbol: "chevron.left.forwardslash.chevron.right"),
    ]

    /// `all`, and the languages of `nativeOnly` with one of these ids,
    /// in the order of the names.
    static func list(with ids: Set<String>) -> [CodeLanguageOption] {
        (all + nativeOnly.filter { ids.contains($0.id) })
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The name of the language of a word of a fence ("JavaScript" for
    /// "js"): of the language with that id, or else of one that has the
    /// word as another name. nil for a word that no language has.
    static func name(of word: String, in languages: [CodeLanguageOption] = all) -> String? {
        option(of: word, in: languages)?.displayName
    }

    /// The language of a word of a fence: the one with that id, or else
    /// one that has the word as another name.
    static func option(of word: String, in languages: [CodeLanguageOption] = all) -> CodeLanguageOption? {
        // A fence with no word is plain text: code with no colors.
        let word = word.isEmpty ? plainTextID : word.lowercased()
        return languages.first { $0.id == word }
            ?? languages.first { $0.aliases.split(separator: " ").contains { $0 == word } }
    }

    /// The language of code with no colors, which a fence with no word is.
    static let plainTextID = "text"

    static let commonIDs = ["swift", "objective-c", "c", "cpp", "python", "javascript", "bash", "json", "html"]
    static let recentKey = "editor.recentCodeLanguages"

    static func matching(_ query: String, in languages: [CodeLanguageOption] = all) -> [CodeLanguageOption] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return languages }
        return languages.filter {
            "\($0.name) \($0.id) \($0.aliases)".localizedStandardContains(query)
                || $0.displayName.localizedStandardContains(query)
        }
    }

    static func options(for ids: [String], in languages: [CodeLanguageOption] = all) -> [CodeLanguageOption] {
        var seen = Set<String>()
        return ids.compactMap { id in
            guard seen.insert(id).inserted else { return nil }
            return languages.first { $0.id == id }
        }
    }

    /// The language that a typed text names: the one with that id or
    /// that name, before one that only has the text in it ("xml" is XML
    /// in a list that has it, and not the HTML that has it as another
    /// name).
    static func best(for query: String, in languages: [CodeLanguageOption] = all) -> CodeLanguageOption? {
        let exact = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // White space names no language (`matching` gives all for it).
        guard !exact.isEmpty else { return nil }
        let matches = matching(query, in: languages)
        return matches.first {
            $0.id == exact || $0.name.lowercased() == exact || $0.displayName.lowercased() == exact
        } ?? matches.first
    }

    /// The last languages that the reader took, of one list: a language
    /// of the native page only is not in the list of the web editor.
    static func recent(in languages: [CodeLanguageOption] = all, defaults: UserDefaults = .standard) -> [CodeLanguageOption] {
        Array(options(for: defaults.stringArray(forKey: recentKey) ?? [], in: languages).prefix(5))
    }

    static func remember(_ id: String, in languages: [CodeLanguageOption] = all, defaults: UserDefaults = .standard) {
        guard languages.contains(where: { $0.id == id }) else { return }
        // The ids of the other list stay: each list shows its own.
        let ids = [id] + (defaults.stringArray(forKey: recentKey) ?? []).filter { $0 != id }
        defaults.set(Array(ids.prefix(10)), forKey: recentKey)
    }
}
