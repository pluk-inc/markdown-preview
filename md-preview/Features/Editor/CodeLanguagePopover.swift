//
//  CodeLanguagePopover.swift
//  md-preview
//

import SwiftUI

/// The list of the languages of a code block: a filter and the names.
/// The formatting bar shows it for a new code block, and the native page
/// for the language of a block that is there (`offersOther`: a typed
/// name that the list does not have is a choice too).
struct CodeLanguagePopover: View {
    var languages = CodeLanguageCatalog.all
    var offersOther = false
    /// The word of the fence of the block now: the row of its language
    /// has the check mark ("": plain text). nil: no row.
    var current: String?
    let select: (String) -> Void
    @State private var query = ""
    @State private var hoveredLanguage: String?
    @FocusState private var filterFocused: Bool
    private var recent: [CodeLanguageOption] { CodeLanguageCatalog.recent(in: languages) }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                Image(systemName: "line.3.horizontal.decrease.circle")
                    .foregroundStyle(.secondary)
                TextField("Filter", text: $query)
                    .textFieldStyle(.plain)
                    .focused($filterFocused)
                    .accessibilityLabel("Filter code languages")
                    .onSubmit {
                        if let best = CodeLanguageCatalog.best(for: query, in: languages) { select(best.id) }
                        else if let other = otherName { select(other) }
                    }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(Color.primary.opacity(0.05), in: Capsule())

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        if !recent.isEmpty { section("Recent", languages: recent, key: "recent") }
                        section("Common", languages: CodeLanguageCatalog.options(for: CodeLanguageCatalog.commonIDs), key: "common")
                        section("All Languages", languages: languages, key: "all")
                    } else {
                        let matches = CodeLanguageCatalog.matching(query, in: languages)
                        if !matches.isEmpty {
                            section("All Languages", languages: matches, key: "filter")
                        }
                        // The typed text as a name of its own, also below
                        // languages that only have it in their names
                        // ("csh" is in "csharp"), when it names none.
                        if let other = otherName, CodeLanguageCatalog.option(of: other, in: languages) == nil,
                           !languages.contains(where: { $0.name.lowercased() == other.lowercased() }) {
                            row(id: "other", glyph: Image(systemName: "plus"),
                                title: Text(String(format: NSLocalizedString("Use “%@”", comment: "The choice of a typed name as the language of a code block"), other))) {
                                select(other)
                            }
                        } else if matches.isEmpty {
                            Text("No matching languages")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                                .padding(8)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 8)
            }
            // The scroller is on the edge of the popover, as in a menu:
            // the scroll view goes through the margin on that side, and
            // the rows keep their place.
            .padding(.trailing, -8)
        }
        .padding(8)
        .frame(width: 220, height: 358)
        .onAppear { filterFocused = true }
    }

    /// The typed text as a name of its own: one word, when the list can
    /// take such a name.
    private var otherName: String? {
        let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return offersOther && !name.isEmpty && !name.contains(where: \.isWhitespace) ? name : nil
    }

    private func section(_ title: LocalizedStringKey, languages: [CodeLanguageOption], key: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
                .padding(.horizontal, 4).padding(.top, 3)
            ForEach(languages) { language in
                row(id: "\(key)-\(language.id)", glyph: glyph(of: language), title: Text(language.displayName),
                    isCurrent: language.id == currentID) {
                    select(language.id)
                }
            }
        }
    }

    /// The id of the language that the word of the fence names.
    private var currentID: String? {
        current.flatMap { CodeLanguageCatalog.option(of: $0, in: languages)?.id }
    }

    /// The picture of a language: its symbol of the system, or its
    /// letters in the weight of a symbol.
    @ViewBuilder
    private func glyph(of language: CodeLanguageOption) -> some View {
        if let symbol = language.symbol { Image(systemName: symbol) }
        else { Text(language.glyph).font(.system(size: 12, weight: .regular, design: .rounded)).fixedSize() }
    }

    /// One row: the check mark of the language of the block, the picture
    /// in a column of its own so that the names start at one place, and
    /// the name.
    private func row(id rowID: String, glyph: some View, title: Text, isCurrent: Bool = false,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold))
                    .opacity(isCurrent ? 1 : 0)
                    .frame(width: 12)
                glyph
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                title.font(.system(size: 13))
                Spacer(minLength: 0)
            }
            .foregroundStyle(.primary)
            .padding(.leading, 4).padding(.trailing, 6)
            .accessibilityValue(isCurrent ? Text("Selected") : Text(""))
            .frame(height: 22)
            .contentShape(Rectangle())
            .background(hoveredLanguage == rowID ? Color.primary.opacity(0.08) : .clear,
                        in: RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .onHover { hoveredLanguage = $0 ? rowID : nil }
    }
}
