import SwiftUI

struct DocumentInfoView: View {
    let name: String
    let size: Int?
    let modified: Date?
    let counts: DocumentCounts
    @Environment(\.dismiss) private var dismiss

    init(url: URL, markdown: String) {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        name = url.lastPathComponent
        size = values?.fileSize
        modified = values?.contentModificationDate
        counts = DocumentCounts(body: MarkdownFrontmatter.split(markdown).body)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("File Name", value: name)
                    if let size {
                        LabeledContent("File Size", value: size.formatted(.byteCount(style: .file)))
                    }
                    if let modified {
                        LabeledContent("Modified") {
                            Text(modified, format: .dateTime.year().month().day().hour().minute())
                        }
                    }
                }
                Section {
                    LabeledContent("Words", value: counts.words.formatted())
                    LabeledContent("Characters", value: counts.characters.formatted())
                    LabeledContent("Lines", value: counts.lines.formatted())
                }
                Section {
                    LabeledContent("Headings", value: counts.headings.formatted())
                    LabeledContent("Links", value: counts.links.formatted())
                    LabeledContent("Images", value: counts.images.formatted())
                }
            }
            .navigationTitle("Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
    }
}
