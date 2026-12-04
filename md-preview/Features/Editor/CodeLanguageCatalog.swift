import Foundation

/// Fence names supported by the bundled editor grammars, plus unhighlighted text.
nonisolated struct CodeLanguageOption: Identifiable, Equatable {
    let id: String
    let name: String
    let glyph: String
    let aliases: String
}

nonisolated enum CodeLanguageCatalog {
    static let all: [CodeLanguageOption] = [
        .init(id: "bash", name: "Bash", glyph: "$", aliases: "shell sh zsh console"),
        .init(id: "c", name: "C", glyph: "C", aliases: "h"),
        .init(id: "cpp", name: "C++", glyph: "C⁺⁺", aliases: "cc hpp"),
        .init(id: "csharp", name: "C#", glyph: "C#", aliases: "cs"),
        .init(id: "css", name: "CSS", glyph: "#", aliases: "scss"),
        .init(id: "go", name: "Go", glyph: "Go", aliases: "golang"),
        .init(id: "hcl", name: "HCL", glyph: "{}", aliases: "terraform tf"),
        .init(id: "html", name: "HTML", glyph: "<>", aliases: "htm xml"),
        .init(id: "java", name: "Java", glyph: "J", aliases: ""),
        .init(id: "javascript", name: "JavaScript", glyph: "JS", aliases: "js jsx node"),
        .init(id: "json", name: "JSON", glyph: "{}", aliases: "jsonc"),
        .init(id: "kotlin", name: "Kotlin", glyph: "K", aliases: "kt"),
        .init(id: "objective-c", name: "Objective-C", glyph: "m", aliases: "objc objectivec"),
        .init(id: "text", name: "Plain Text", glyph: "¶", aliases: "txt plaintext"),
        .init(id: "python", name: "Python", glyph: "Py", aliases: "py"),
        .init(id: "ruby", name: "Ruby", glyph: "Rb", aliases: "rb"),
        .init(id: "rust", name: "Rust", glyph: "Rs", aliases: "rs"),
        .init(id: "sql", name: "SQL", glyph: "SQL", aliases: ""),
        .init(id: "swift", name: "Swift", glyph: "", aliases: ""),
        .init(id: "toml", name: "TOML", glyph: "T", aliases: ""),
        .init(id: "typescript", name: "TypeScript", glyph: "TS", aliases: "ts tsx"),
        .init(id: "yaml", name: "YAML", glyph: "Y", aliases: "yml"),
    ].sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

    /// More languages whose code the native page colors. A list for
    /// that page has those of them that its core offers (`list(with:)`).
    static let nativeOnly: [CodeLanguageOption] = [
        .init(id: "diff", name: "Diff", glyph: "±", aliases: "patch"),
        .init(id: "graphql", name: "GraphQL", glyph: "GQ", aliases: "gql"),
        .init(id: "ini", name: "INI", glyph: "[]", aliases: ""),
        .init(id: "less", name: "Less", glyph: "{}", aliases: ""),
        .init(id: "lua", name: "Lua", glyph: "Lu", aliases: ""),
        .init(id: "makefile", name: "Makefile", glyph: "Mk", aliases: "make mk"),
        .init(id: "markdown", name: "Markdown", glyph: "M↓", aliases: "md"),
        .init(id: "perl", name: "Perl", glyph: "Pl", aliases: "pl"),
        .init(id: "php", name: "PHP", glyph: "<?", aliases: ""),
        .init(id: "r", name: "R", glyph: "R", aliases: ""),
        .init(id: "scss", name: "SCSS", glyph: "#", aliases: ""),
        .init(id: "vbnet", name: "Visual Basic", glyph: "VB", aliases: "vb"),
        .init(id: "wasm", name: "WebAssembly", glyph: "WA", aliases: ""),
        .init(id: "xml", name: "XML", glyph: "<>", aliases: ""),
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
        let word = word.lowercased()
        return (languages.first { $0.id == word }
            ?? languages.first { $0.aliases.split(separator: " ").contains { $0 == word } })?.name
    }

    static let commonIDs = ["swift", "objective-c", "c", "cpp", "python", "javascript", "bash", "json", "html"]
    static let recentKey = "editor.recentCodeLanguages"

    static func matching(_ query: String, in languages: [CodeLanguageOption] = all) -> [CodeLanguageOption] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return languages }
        return languages.filter { "\($0.name) \($0.id) \($0.aliases)".localizedStandardContains(query) }
    }

    static func options(for ids: [String]) -> [CodeLanguageOption] {
        var seen = Set<String>()
        return ids.compactMap { id in
            guard seen.insert(id).inserted else { return nil }
            return all.first { $0.id == id }
        }
    }

    static func recent(defaults: UserDefaults = .standard) -> [CodeLanguageOption] {
        Array(options(for: defaults.stringArray(forKey: recentKey) ?? []).prefix(5))
    }

    static func remember(_ id: String, defaults: UserDefaults = .standard) {
        guard all.contains(where: { $0.id == id }) else { return }
        let ids = [id] + recent(defaults: defaults).map(\.id).filter { $0 != id }
        defaults.set(Array(ids.prefix(5)), forKey: recentKey)
    }
}
