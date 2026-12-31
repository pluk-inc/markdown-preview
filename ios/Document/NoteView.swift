import SwiftUI

struct NoteView: View {
    let text: String

    var body: some View {
        ViewThatFits(in: .vertical) {
            note
            ScrollView { note }
        }
    }

    private var note: some View {
        Text(text)
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: 340)
    }
}
